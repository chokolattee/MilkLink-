/* eslint-disable no-console */
// One-time migration to donation-based inventory (no bag or bottle records).
// Review it, back up the database, then run it once after deploying the new code:
//
//   node scripts/migrateDonationInventory.js                    (dry run: prints what would change)
//   node scripts/migrateDonationInventory.js --apply            (writes the changes)
//   node scripts/migrateDonationInventory.js --apply --drop-inventories
//                                                               (also drops the old `inventories` collection)
//
// 1. Donations become the inventory record: each donation's raw-milk Inventory
//    record is copied onto it (milkStage, inventoryState, facility, storageUnit,
//    storageDate, raw expiration, movements). Donations whose milk was already
//    bottled follow their batch's stage. Donations without an Inventory record
//    get a stage derived from donationStage.
// 2. Batches: donors (every mother, from the donations), donationCount, and the
//    dispensing ledger rebuilt from the old bottles (available, reserved,
//    dispensed, discarded) plus the pasteurized fridge. bottles/bottleCount are removed.
// 3. Requests: bottle allocations are merged into one allocation per batch.
// 4. Schedules: per-bag estimates become one estimated total (mL); estimatedBags is removed.
// 5. QR tokens: donor profiles get a permanent token (the token of their account
//    when it already had one, so printed codes keep working); donations get one.
//    Existing tokens are never replaced (all writes filter on qrToken: null).
// 6. Inventory states Reserved/Pooled/Dispensed no longer exist on any record.
//
// Without --drop-inventories nothing is deleted except the removed fields above.
require('dotenv').config();
const crypto = require('crypto');
const mongoose = require('mongoose');
const { connectDatabase } = require('../config/database');

const token = () => crypto.randomBytes(24).toString('base64url');
const MOVES = new Set(['Stored', 'VolumeCorrected', 'StageChanged', 'AddedToBatch', 'RemovedFromBatch', 'Pasteurized', 'Released', 'Depleted', 'Discarded']);
const MOVE_MAP = { Pooled: 'Pasteurized' };

function stageFromDonationStage(stage) {
  if (['PendingDonorBloodScreening', 'DonorScreening', 'DonorDeferred', 'DonorDisqualified'].includes(stage)) return 'RawAwaitingDonorScreening';
  if (stage === 'ScheduledForPasteurization') return 'RawForPasteurization';
  if (stage === 'ProcessingMilkScreening') return 'PasteurizedAwaitingCulture';
  if (stage === 'Completed') return 'PasteurizedForDispensing';
  return null;
}

async function main() {
  const apply = process.argv.includes('--apply');
  const drop = process.argv.includes('--drop-inventories');
  await connectDatabase();
  const db = mongoose.connection.db;
  const donations = db.collection('donations');
  const batches = db.collection('milkbatches');
  const inventories = db.collection('inventories');
  const requests = db.collection('requests');
  const schedules = db.collection('schedules');
  const donors = db.collection('donors');
  const users = db.collection('users');
  console.log(apply ? 'Applying changes.' : 'Dry run: nothing is written.');

  const batchById = new Map((await batches.find({}).toArray()).map((b) => [String(b._id), b]));

  // 1. Donations
  let moved = 0;
  for await (const d of donations.find({ milkStage: { $exists: false } })) {
    const raw = await inventories.findOne({ donation: d._id, unitType: 'RawMilk' });
    const batch = d.batch ? batchById.get(String(d.batch)) : null;
    const set = {};
    if (raw) {
      set.facility = raw.facility;
      set.storageUnit = raw.storageUnit;
      set.storageDate = raw.storageDate;
      set.rawExpirationDate = raw.expirationDate || null;
      set.movements = (raw.movements || [])
        .map((m) => ({ ...m, activity: MOVE_MAP[m.activity] || m.activity }))
        .filter((m) => MOVES.has(m.activity))
        .map(({ relatedRequest, ...m }) => m);
      if (raw.state === 'Discarded') {
        set.milkStage = raw.stage;
        set.inventoryState = 'Discarded';
      } else if (raw.state === 'Pooled' && batch) {
        set.milkStage = batch.stage || raw.stage;
        set.inventoryState = batch.status === 'Rejected' ? 'Discarded' : 'InStock';
        if (batch.storageUnit === undefined) {
          const bottle = await inventories.findOne({ batch: batch._id, unitType: 'Bottle' });
          if (bottle) {
            set.facility = bottle.facility;
            set.storageUnit = bottle.storageUnit;
          }
        }
      } else {
        set.milkStage = batch && batch.stage ? batch.stage : raw.stage;
        set.inventoryState = batch && batch.status === 'Rejected' ? 'Discarded' : 'InStock';
      }
    } else {
      set.milkStage = batch && batch.stage ? batch.stage : stageFromDonationStage(d.donationStage);
      set.inventoryState = d.donationStage === 'Rejected' || (batch && batch.status === 'Rejected') ? 'Discarded' : 'InStock';
      set.movements = [];
    }
    if (!set.milkStage) set.milkStage = 'RawAwaitingDonorScreening';
    set.assignedPersonnel = d.collectionDetails && d.collectionDetails.recordedBy ? [d.collectionDetails.recordedBy] : [];
    moved += 1;
    if (apply) await donations.updateOne({ _id: d._id }, { $set: set });
  }
  console.log(`Donations given inventory fields: ${moved}`);

  // 2. Batches
  let batchCount = 0;
  for (const b of batchById.values()) {
    if (b.donors && b.availableVolumeMl != null && b.bottles === undefined) continue;
    const ds = await donations.find({ _id: { $in: b.donations || [] } }, { projection: { donor: 1, totalVolumeMl: 1 } }).toArray();
    const donorIds = [...new Map(ds.map((x) => [String(x.donor), x.donor])).values()];
    const bottles = await inventories.find({ batch: b._id, unitType: 'Bottle' }).toArray();
    const sum = (pred, field) => bottles.filter(pred).reduce((s, x) => s + (x[field] || 0), 0);
    const totalVolumeMl = Math.round(ds.reduce((s, x) => s + (x.totalVolumeMl || 0), 0) * 100) / 100;
    const set = {
      donors: donorIds,
      donationCount: ds.length,
      totalVolumeMl,
      availableVolumeMl: b.status === 'Approved' ? sum((x) => x.state === 'InStock', 'currentVolumeMl') : 0,
      reservedVolumeMl: sum((x) => x.state === 'Reserved', 'currentVolumeMl'),
      dispensedVolumeMl: sum((x) => x.state === 'Dispensed', 'initialVolumeMl'),
      discardedVolumeMl: b.status === 'Rejected' ? totalVolumeMl : sum((x) => x.state === 'Discarded', 'initialVolumeMl'),
    };
    if (bottles[0]) {
      set.facility = bottles[0].facility;
      set.storageUnit = bottles[0].storageUnit;
    }
    batchCount += 1;
    if (apply) await batches.updateOne({ _id: b._id }, { $set: set, $unset: { bottles: '', bottleCount: '' } });
  }
  console.log(`Batches rebuilt: ${batchCount}`);

  // Depleted: donations of approved batches with nothing left.
  if (apply) {
    for await (const b of batches.find({ status: 'Approved', availableVolumeMl: 0, reservedVolumeMl: 0, dispensedVolumeMl: { $gt: 0 } })) {
      await donations.updateMany({ _id: { $in: b.donations || [] }, inventoryState: 'InStock' }, { $set: { inventoryState: 'Depleted' } });
    }
  }

  // 3. Requests
  let reqCount = 0;
  for await (const r of requests.find({ 'allocations.inventory': { $exists: true } })) {
    const merged = new Map();
    for (const a of r.allocations || []) {
      if (!a.batch) continue;
      const k = String(a.batch);
      const m = merged.get(k) || { batch: a.batch, batchNumber: a.batchNumber, storageUnit: a.storageUnit, expirationDate: a.expirationDate, quantityMl: 0, dispensedMl: null, allocatedBy: a.allocatedBy, allocatedAt: a.allocatedAt };
      m.quantityMl += a.quantityMl || 0;
      merged.set(k, m);
    }
    const dispensed = r.dispensing && r.dispensing.releaseDate;
    const allocations = [...merged.values()].map((a) => ({ ...a, dispensedMl: dispensed ? a.quantityMl : null }));
    reqCount += 1;
    if (apply) await requests.updateOne({ _id: r._id }, { $set: { allocations } });
  }
  console.log(`Requests with bottle allocations merged per batch: ${reqCount}`);

  // 4. Schedules
  const schedCount = await schedules.countDocuments({ estimatedBags: { $exists: true } });
  console.log(`Schedules with per-bag estimates converted: ${schedCount}`);
  if (apply && schedCount) {
    for await (const s of schedules.find({ estimatedBags: { $exists: true } })) {
      const ml = s.estimatedVolumeMl || (s.estimatedBags || []).reduce((sum, x) => sum + (x.volumeMl || 0), 0);
      await schedules.updateOne({ _id: s._id }, { $set: { estimatedVolume: ml || null, estimatedVolumeUnit: ml ? 'mL' : null, estimatedVolumeMl: ml || 0 }, $unset: { estimatedBags: '' } });
    }
  }

  // 5. QR tokens (fill-only)
  let donorTokens = 0;
  for await (const p of donors.find({ qrToken: null })) {
    const owner = p.user ? await users.findOne({ _id: p.user, qrToken: { $type: 'string' } }) : null;
    donorTokens += 1;
    if (apply) {
      await donors.updateOne({ _id: p._id, qrToken: null }, { $set: { qrToken: owner ? owner.qrToken : token(), qrTokenIssuedAt: (owner && owner.qrTokenIssuedAt) || new Date() } });
    }
  }
  console.log(`Donor profiles given their permanent QR token: ${donorTokens}`);
  const donationTokens = await donations.countDocuments({ qrToken: null });
  console.log(`Donations given a QR token: ${donationTokens}`);
  if (apply) {
    for await (const d of donations.find({ qrToken: null }, { projection: { _id: 1 } })) {
      await donations.updateOne({ _id: d._id, qrToken: null }, { $set: { qrToken: token(), qrTokenIssuedAt: new Date() } });
    }
  }

  // 6. Indexes for the new fields
  if (apply) {
    const { Donation, MilkBatch, Donor } = require('../models');
    await Promise.all([Donation.syncIndexes(), MilkBatch.syncIndexes(), Donor.syncIndexes()]);
    console.log('Indexes synced for donations, milkbatches and donors.');
  }

  if (drop) {
    if (!apply) console.log('--drop-inventories is ignored on a dry run.');
    else if (await db.listCollections({ name: 'inventories' }).hasNext()) {
      await inventories.drop();
      console.log('Dropped the old inventories collection.');
    }
  }

  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
