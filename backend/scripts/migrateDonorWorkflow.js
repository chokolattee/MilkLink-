/* eslint-disable no-console */
// One-time migration for the revised donor, donation, inventory and recipient
// workflow. Review it, then run it once after deploying the new code:
//
//   node scripts/migrateDonorWorkflow.js            (dry run: prints what would change)
//   node scripts/migrateDonorWorkflow.js --apply    (writes the changes)
//
// 1. Donor screening statuses (statuses.json legacyEligibilityStatuses):
//      Eligible -> Qualified, Deferred -> TemporarilyDeferred, Ineligible -> Disqualified.
//    Each changed donor gets an eligibilityHistory entry. Remarks stay as recorded.
//    Old "Deferred" decisions become Temporarily Deferred: review any that the
//    milk bank meant as permanent and change them in Donor Management.
// 2. Donations: volumeUnit "mL" on records without one. Historical per-bag
//    records and totals are kept unchanged.
// 3. Recipient applications still open (Submitted, UnderReview, ForCorrection):
//    first-time requirements are set from the documents already submitted
//    (Clinical Abstract, Prescription: Submitted; Counseling: Missing). Staff
//    then verify them. Approved and Rejected applications are left as they were.
// 4. Approved batches: their staff-entered expiration date is copied into
//    batch.expiration (source "Entered"). No shelf life is assumed.
// 5. Donor and recipient accounts get a random profile QR token.
//
// Nothing is deleted.
require('dotenv').config();
const crypto = require('crypto');
const mongoose = require('mongoose');
const { connectDatabase } = require('../config/database');
const { statuses } = require('../config/contracts');

const MAP = statuses.legacyEligibilityStatuses;
const OPEN_APPS = ['Submitted', 'UnderReview', 'ForCorrection'];

async function main() {
  const apply = process.argv.includes('--apply');
  await connectDatabase();
  const db = mongoose.connection.db;
  const now = new Date();
  console.log(apply ? 'Applying changes.' : 'Dry run: nothing is written.');

  // 1. Donor screening statuses
  const donors = db.collection('donors');
  for (const [from, to] of Object.entries(MAP)) {
    const count = await donors.countDocuments({ eligibilityStatus: from });
    console.log(`Donors ${from} -> ${to}: ${count}`);
    if (apply && count) {
      await donors.updateMany(
        { eligibilityStatus: from },
        { $set: { eligibilityStatus: to }, $push: { eligibilityHistory: { from, to, at: now, note: 'Migrated to the revised screening statuses' } } }
      );
    }
  }

  // 2. Donation volume unit
  const donations = db.collection('donations');
  const noUnit = await donations.countDocuments({ volumeUnit: { $exists: false } });
  console.log(`Donations without a volume unit (set to mL): ${noUnit}`);
  if (apply && noUnit) await donations.updateMany({ volumeUnit: { $exists: false } }, { $set: { volumeUnit: 'mL' } });

  // 3. Open recipient applications
  const apps = db.collection('recipientapplications');
  const open = await apps.find({ status: { $in: OPEN_APPS }, requirements: { $exists: false } }).toArray();
  console.log(`Open recipient applications without requirements: ${open.length}`);
  for (const a of open) {
    const sd = a.supportingDocuments || {};
    const req = (files) => ((files || []).length ? { files, status: 'Submitted', submittedAt: a.submittedAt || now, verifiedBy: null, verifiedAt: null, remarks: '' } : { files: [], status: 'Missing', submittedAt: null, verifiedBy: null, verifiedAt: null, remarks: '' });
    const requirements = { clinicalAbstract: req(sd.clinicalAbstract), prescription: req(sd.prescription), counseling: req([]) };
    console.log(`  ${a.referenceNumber}: abstract ${requirements.clinicalAbstract.status}, prescription ${requirements.prescription.status}, counseling Missing`);
    if (apply) await apps.updateOne({ _id: a._id, requirements: { $exists: false } }, { $set: { requirements, isFirstTime: a.isFirstTime !== false } });
  }

  // 4. Approved batch expiration
  const batches = db.collection('milkbatches');
  const inventories = db.collection('inventories');
  const approved = await batches.find({ status: 'Approved', 'expiration.expirationDate': null }).project({ batchNumber: 1, processing: 1 }).toArray();
  console.log(`Approved batches without batch.expiration: ${approved.length}`);
  for (const b of approved) {
    const bottle = await inventories.findOne({ batch: b._id, unitType: 'Bottle', expirationDate: { $ne: null } }, { projection: { expirationDate: 1 } });
    if (!bottle) {
      console.log(`  ${b.batchNumber}: no bottle expiration recorded, left unchanged`);
      continue;
    }
    const p = (b.processing && b.processing.pasteurization) || {};
    console.log(`  ${b.batchNumber}: expires ${bottle.expirationDate.toISOString().slice(0, 10)}`);
    if (apply) {
      await batches.updateOne(
        { _id: b._id },
        { $set: { expiration: { shelfLifeMonths: null, basisDate: p.completedAt || p.date || null, expirationDate: bottle.expirationDate, source: 'Entered' } } }
      );
    }
  }

  // 5. Profile QR tokens
  const users = db.collection('users');
  const needQr = await users
    .find({ qrToken: null, $or: [{ donor: { $ne: null } }, { recipient: { $ne: null } }], role: { $nin: ['Staff', 'Admin', 'SuperAdmin'] } })
    .project({ _id: 1 })
    .toArray();
  console.log(`Donor and recipient accounts without a QR token: ${needQr.length}`);
  if (apply) {
    for (const u of needQr) {
      await users.updateOne({ _id: u._id, qrToken: null }, { $set: { qrToken: crypto.randomBytes(24).toString('base64url'), qrTokenIssuedAt: now } });
    }
  }

  // 6. Milk batch QR tokens for batches created before batch QR codes. Only
  // batches without a token are touched; existing tokens are never replaced.
  const batches = db.collection('milkbatches');
  const needBatchQr = await batches.find({ qrToken: null }).project({ _id: 1 }).toArray();
  console.log(`Milk batches without a QR token: ${needBatchQr.length}`);
  if (apply) {
    for (const b of needBatchQr) {
      await batches.updateOne({ _id: b._id, qrToken: null }, { $set: { qrToken: crypto.randomBytes(24).toString('base64url'), qrTokenIssuedAt: now } });
    }
  }

  console.log(apply ? 'Done.' : 'Run again with --apply to write these changes.');
  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
