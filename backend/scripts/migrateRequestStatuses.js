/* eslint-disable no-console */
// One-time migration of milk requests to the TCHMB statuses
// (Pending, Reserved, Done, Canceled). Run once after deploying the new code:
//
//   node scripts/migrateRequestStatuses.js            (dry run: prints what would change)
//   node scripts/migrateRequestStatuses.js --apply    (writes the changes)
//
// Old status                                  -> new status
//   Submitted, UnderReview, ForCorrection,
//   Approved, WaitingForMilkAvailability      -> Pending
//   ForPreparation, ReadyForRelease           -> Pending, and the old part-bottle
//                                                allocations are released so an admin
//                                                reserves whole bottles again
//   ForPickupOrDelivery (already dispensed)   -> Reserved (dispensed; waits for the
//                                                signed hand-over to become Done)
//   Completed                                 -> Done
//   Rejected, Cancelled                       -> Canceled
//
// Nothing is deleted. Each changed request gets a statusHistory entry saying it
// was migrated. Recipient.latestRequestStatus is mapped the same way.
require('dotenv').config();
const mongoose = require('mongoose');
const { connectDatabase } = require('../config/database');

const MAP = {
  Submitted: 'Pending',
  UnderReview: 'Pending',
  ForCorrection: 'Pending',
  Approved: 'Pending',
  WaitingForMilkAvailability: 'Pending',
  ForPreparation: 'Pending',
  ReadyForRelease: 'Pending',
  ForPickupOrDelivery: 'Reserved',
  Completed: 'Done',
  Rejected: 'Canceled',
  Cancelled: 'Canceled',
};
const RELEASE_ALLOCATIONS = ['ForPreparation', 'ReadyForRelease'];

async function main() {
  const apply = process.argv.includes('--apply');
  await connectDatabase();
  const db = mongoose.connection.db;
  const requests = db.collection('requests');
  const inventories = db.collection('inventories');
  const recipients = db.collection('recipients');

  const old = await requests.find({ status: { $in: Object.keys(MAP) } }).toArray();
  console.log(`${old.length} request(s) use an old status.${apply ? '' : ' Dry run: nothing is written.'}`);
  const now = new Date();

  for (const r of old) {
    const to = MAP[r.status];
    const release = RELEASE_ALLOCATIONS.includes(r.status) && Array.isArray(r.allocations) && r.allocations.length > 0;
    console.log(`${r.requestNumber}: ${r.status} -> ${to}${release ? ` (releasing ${r.allocations.length} allocation(s))` : ''}`);
    if (!apply) continue;

    if (release) {
      for (const a of r.allocations) {
        await inventories.updateOne(
          { _id: a.inventory, allocatedVolumeMl: { $gte: a.quantityMl } },
          {
            $inc: { allocatedVolumeMl: -a.quantityMl },
            $push: { movements: { type: 'Allocation', at: now, quantityMl: -a.quantityMl, relatedRequest: r._id, remarks: 'Allocation released by the TCHMB request migration' } },
          }
        );
      }
    }
    const set = { status: to };
    if (release) set.allocations = [];
    if (to === 'Canceled' && !(r.cancellation && r.cancellation.canceledAt)) {
      const last = (r.statusHistory || []).slice(-1)[0] || {};
      set.cancellation = { reason: last.note || `${r.status} before the TCHMB workflow`, canceledBy: last.by || null, canceledAt: last.at || r.updatedAt || now };
    }
    if (r.dailyVolumeMl == null) set.dailyVolumeMl = null;
    if (r.durationDays == null) set.durationDays = null;
    await requests.updateOne(
      { _id: r._id, status: r.status },
      { $set: set, $push: { statusHistory: { from: r.status, to, at: now, note: 'Migrated to the TCHMB request statuses' } } }
    );
  }

  const recipientOld = await recipients.countDocuments({ latestRequestStatus: { $in: Object.keys(MAP) } });
  console.log(`${recipientOld} recipient(s) have an old latestRequestStatus.`);
  if (apply) {
    for (const [from, to] of Object.entries(MAP)) {
      await recipients.updateMany({ latestRequestStatus: from }, { $set: { latestRequestStatus: to } });
    }
  }

  // Bottles: reservedFor is new; existing bottles simply have no value, which reads as "not reserved".
  console.log(apply ? 'Done.' : 'Run again with --apply to write these changes.');
  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
