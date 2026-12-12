// Background reminders and alerts. They only notify people: they never change
// milk, requests or schedules on their own. Every notice uses a dedupeKey,
// so repeated runs (or a restart) never send the same notice twice.
// Run on one server instance only (JOBS_ENABLED).
const { Schedule, Event, Inventory, Request, Announcement, Article, User, Donor } = require('../models');
const notifications = require('./notificationService');
const { audienceQueries } = require('../utils/notificationRules');

const HOUR = 3600000;
const today = () => new Date().toISOString().slice(0, 10);

async function pickupReminders(now = new Date()) {
  const soon = await Schedule.find({
    status: { $in: ['Scheduled', 'Assigned', 'Rescheduled'] },
    pickupAt: { $gte: now, $lte: new Date(now.getTime() + 24 * HOUR) },
  }).select('donor assignedPersonnel scheduleCode pickupAt');
  for (const s of soon) {
    const donor = await Donor.findById(s.donor).select('user');
    const key = `schedule:${s._id}:reminder:${s.pickupAt.getTime()}`; // a reschedule gets its own reminder
    if (donor && donor.user) {
      await notifications.notify(donor.user, {
        type: 'schedule.reminder',
        title: 'Pickup reminder',
        body: 'Your milk pickup is within the next 24 hours. Open MilkLink for the time.',
        link: { entityType: 'Schedule', entityId: s._id },
        dedupeKey: key,
      });
    }
    if (s.assignedPersonnel) {
      await notifications.notify(s.assignedPersonnel, {
        type: 'schedule.reminder',
        title: 'Pickup reminder',
        body: `Pickup ${s.scheduleCode} is within the next 24 hours.`,
        link: { entityType: 'Schedule', entityId: s._id },
        dedupeKey: key,
      });
    }
  }
  return soon.length;
}

async function eventReminders(now = new Date()) {
  const events = await Event.find({
    status: 'Published',
    date: { $gte: new Date(now.getTime() - 12 * HOUR), $lte: new Date(now.getTime() + 36 * HOUR) },
  }).select('title participants');
  for (const e of events) {
    const users = e.participants.filter((p) => p.status === 'Registered').map((p) => p.user);
    await notifications.notifyMany(users, {
      type: 'event.reminder',
      title: 'Event reminder',
      body: `"${e.title}" is coming up. Open MilkLink for the time and venue.`,
      link: { entityType: 'Event', entityId: e._id },
      dedupeKey: `event:${e._id}:reminder`,
    });
  }
  return events.length;
}

/** Alerts inventory staff about expired and soon-expiring released bottles (once a day). */
async function expiryAlerts(now = new Date()) {
  const [expired, soon] = await Promise.all([
    Inventory.countDocuments({ status: 'Released', expirationDate: { $ne: null, $lte: now } }),
    Inventory.countDocuments({ status: 'Released', expirationDate: { $gt: now, $lte: new Date(now.getTime() + 72 * HOUR) } }),
  ]);
  if (!expired && !soon) return 0;
  const staff = await notifications.staffWith('inventory.manage', 'storage.manage');
  const parts = [];
  if (expired) parts.push(`${expired} released bottle(s) are past their expiration date and cannot be allocated`);
  if (soon) parts.push(`${soon} bottle(s) expire within 3 days`);
  await notifications.notifyMany(staff, {
    type: 'inventory.expiry',
    title: 'Milk expiry alert',
    body: `${parts.join('; ')}.`,
    dedupeKey: `inventory-expiry:${today()}`,
  });
  return expired + soon;
}

// Raw (unpasteurized) milk still in storage. Its expiration is set at receiving:
// 14 days after the earliest expression date.
const RAW_HELD = ['PendingScreening', 'Quarantine', 'AwaitingPasteurization'];

/**
 * Warns admins and storage staff when stored raw milk expires within 7 days.
 * One notice per donation and expiration date, so daily runs never repeat it.
 * Only notifies: inventory status is not changed.
 */
async function rawMilkExpiryAlerts(now = new Date()) {
  const rows = await Inventory.aggregate([
    {
      $match: {
        unitType: 'Bag',
        status: { $in: RAW_HELD },
        expirationDate: { $ne: null, $lte: new Date(now.getTime() + 7 * 24 * HOUR) },
      },
    },
    { $group: { _id: { donation: '$donation', expirationDate: '$expirationDate' }, bags: { $sum: 1 }, volumeMl: { $sum: '$currentVolumeMl' }, units: { $addToSet: '$storageUnit' } } },
    { $lookup: { from: 'donations', localField: '_id.donation', foreignField: '_id', as: 'donation', pipeline: [{ $project: { donationCode: 1 } }] } },
  ]);
  if (!rows.length) return 0;
  const staff = await notifications.staffWith('storage.manage', 'inventory.manage');
  for (const r of rows) {
    const code = r.donation[0] ? r.donation[0].donationCode : 'A donation';
    const when = r._id.expirationDate.toISOString().slice(0, 10);
    const past = r._id.expirationDate <= now;
    await notifications.notifyMany(staff, {
      type: 'inventory.expiry',
      title: past ? 'Stored raw milk has expired' : 'Stored raw milk expires soon',
      body: `${code}: ${r.bags} bag(s), ${r.volumeMl} mL in ${r.units.filter(Boolean).join(', ')} ${past ? 'expired' : 'expires'} on ${when}.`,
      link: r._id.donation ? { entityType: 'Donation', entityId: r._id.donation } : null,
      dedupeKey: `raw-expiry:${r._id.donation}:${when}`,
    });
  }
  return rows.length;
}

/**
 * Tells request admins when released milk could now cover a Pending request
 * (one that stays Pending because stock was short). Reservation stays manual.
 */
async function waitingRequestAlerts() {
  const waiting = await Request.find({ status: 'Pending' }).select('requestNumber requestedQuantityMl').sort({ requestDate: 1 });
  if (!waiting.length) return 0;
  const [row] = await Inventory.aggregate([
    {
      $match: {
        unitType: 'Bottle', status: 'Released', reservedFor: null, allocatedVolumeMl: { $lte: 0 },
        $or: [{ expirationDate: null }, { expirationDate: { $gt: new Date() } }],
      },
    },
    { $group: { _id: null, ml: { $sum: '$currentVolumeMl' } } },
  ]);
  const available = row ? row.ml : 0;
  const coverable = waiting.filter((r) => r.requestedQuantityMl <= available);
  if (!coverable.length) return 0;
  const staff = await notifications.staffWith('requests.manage');
  for (const r of coverable) {
    await notifications.notifyMany(staff, {
      type: 'request.milk_available',
      title: 'Milk available for a pending request',
      body: `Released milk may now cover request ${r.requestNumber}. Open it to reserve bottles.`,
      link: { entityType: 'Request', entityId: r._id },
      dedupeKey: `request:${r._id}:available:${today()}`,
    });
  }
  return coverable.length;
}


/** Notifies the audience of announcements once they are published (including scheduled ones). */
async function announcementFanOut(now = new Date()) {
  const due = await Announcement.find({
    status: 'Published',
    notifiedAt: null,
    $or: [{ publicationDate: null }, { publicationDate: { $lte: now } }],
  }).select('title targetAudience');
  for (const a of due) {
    const queries = audienceQueries(a.targetAudience);
    if (queries.length) {
      const users = await User.find({ $or: queries }).select('_id');
      await notifications.notifyMany(users.map((u) => u._id), {
        type: 'announcement.published',
        title: 'New announcement',
        body: a.title.slice(0, 300),
        link: { entityType: 'Announcement', entityId: a._id },
        dedupeKey: `announcement:${a._id}`,
      });
    }
    await Announcement.updateOne({ _id: a._id }, { $set: { notifiedAt: now } });
  }
  return due.length;
}

/**
 * Notifies the audience of newly published articles. Articles published before
 * this job existed (more than 7 days ago) are only marked, never announced late.
 */
async function articleFanOut(now = new Date()) {
  const due = await Article.find({
    status: 'Published',
    notifiedAt: null,
    $or: [{ publicationDate: null }, { publicationDate: { $lte: now } }],
  }).select('title targetAudience publicationDate createdAt');
  const stale = new Date(now.getTime() - 7 * 24 * HOUR);
  for (const a of due) {
    const published = a.publicationDate || a.createdAt;
    const queries = audienceQueries(a.targetAudience);
    if (queries.length && published && published >= stale) {
      const users = await User.find({ $or: queries }).select('_id');
      await notifications.notifyMany(users.map((u) => u._id), {
        type: 'article.published',
        title: 'New article',
        body: a.title.slice(0, 300),
        link: { entityType: 'Article', entityId: a._id },
        dedupeKey: `article:${a._id}`,
      });
    }
    await Article.updateOne({ _id: a._id }, { $set: { notifiedAt: now } });
  }
  return due.length;
}

const JOBS = { pickupReminders, eventReminders, expiryAlerts, rawMilkExpiryAlerts, waitingRequestAlerts, announcementFanOut, articleFanOut };

let timer = null;
let running = false;

async function runAll() {
  if (running) return; // never overlap runs
  running = true;
  try {
    for (const [name, job] of Object.entries(JOBS)) {
      try {
        await job();
      } catch (err) {
        console.warn(`Job ${name} failed:`, err.message);
      }
    }
  } finally {
    running = false;
  }
}

function start(intervalMinutes) {
  if (timer) return;
  setTimeout(runAll, 10000); // shortly after start-up
  timer = setInterval(runAll, intervalMinutes * 60000);
  console.log(`Background jobs every ${intervalMinutes} minute(s)`);
}

function stop() {
  if (timer) clearInterval(timer);
  timer = null;
}

module.exports = { start, stop, runAll, ...JOBS };
