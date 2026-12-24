// Background reminders and alerts. They only notify people: they never change
// milk, requests or schedules on their own. Every notice uses a dedupeKey,
// so repeated runs (or a restart) never send the same notice twice.
// Run on one server instance only (JOBS_ENABLED).
const { Schedule, Event, Donation, MilkBatch, Request, Announcement, Article, User, Donor } = require('../models');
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

/** Alerts inventory staff about expired and soon-expiring Stage D batches with milk left (once a day). */
async function expiryAlerts(now = new Date()) {
  const stageD = { status: 'Approved', stage: 'PasteurizedForDispensing', availableVolumeMl: { $gt: 0 } };
  const [expired, soon] = await Promise.all([
    MilkBatch.countDocuments({ ...stageD, 'expiration.expirationDate': { $ne: null, $lte: now } }),
    MilkBatch.countDocuments({ ...stageD, 'expiration.expirationDate': { $gt: now, $lte: new Date(now.getTime() + 72 * HOUR) } }),
  ]);
  if (!expired && !soon) return 0;
  const staff = await notifications.staffWith('inventory.manage', 'storage.manage');
  const parts = [];
  if (expired) parts.push(`${expired} batch(es) ready for dispensing are past their expiration date and cannot be reserved`);
  if (soon) parts.push(`${soon} batch(es) expire within 3 days`);
  await notifications.notifyMany(staff, {
    type: 'inventory.expiry',
    title: 'Milk expiry alert',
    body: `${parts.join('; ')}.`,
    dedupeKey: `inventory-expiry:${today()}`,
  });
  return expired + soon;
}

/**
 * Warns admins and storage staff when a stored raw donation (Stages A and B,
 * in stock) expires within 7 days. The raw expiration date is set at
 * collection only when RAW_MILK_SHELF_LIFE_DAYS is configured. One notice per
 * donation and expiration date, so daily runs never repeat it. Only notifies.
 */
async function rawMilkExpiryAlerts(now = new Date()) {
  const rows = await Donation.find({
    inventoryState: 'InStock',
    milkStage: { $in: ['RawAwaitingDonorScreening', 'RawForPasteurization'] },
    rawExpirationDate: { $ne: null, $lte: new Date(now.getTime() + 7 * 24 * HOUR) },
  })
    .select('donationCode totalVolumeMl storageUnit rawExpirationDate')
    .limit(500)
    .lean();
  if (!rows.length) return 0;
  const staff = await notifications.staffWith('storage.manage', 'inventory.manage');
  for (const r of rows) {
    const when = r.rawExpirationDate.toISOString().slice(0, 10);
    const past = r.rawExpirationDate <= now;
    await notifications.notifyMany(staff, {
      type: 'inventory.expiry',
      title: past ? 'Stored raw milk has expired' : 'Stored raw milk expires soon',
      body: `${r.donationCode}: ${r.totalVolumeMl} mL in ${r.storageUnit || 'storage'} ${past ? 'expired' : 'expires'} on ${when}.`,
      link: { entityType: 'Donation', entityId: r._id },
      dedupeKey: `raw-expiry:${r._id}:${when}`,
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
  const available = await require('./inventoryService').dispensableMl();
  const coverable = waiting.filter((r) => r.requestedQuantityMl <= available);
  if (!coverable.length) return 0;
  const staff = await notifications.staffWith('requests.manage');
  for (const r of coverable) {
    await notifications.notifyMany(staff, {
      type: 'request.milk_available',
      title: 'Milk available for a pending request',
      body: `Released milk may now cover request ${r.requestNumber}. Open it to reserve milk.`,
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
