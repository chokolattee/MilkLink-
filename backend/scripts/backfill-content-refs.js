/* eslint-disable no-console */
// One-time backfill: gives announcements, articles and events made before
// opaque refs existed their `ref` (used in page URLs instead of the _id).
//
//   node scripts/backfill-content-refs.js            (dry run: counts only)
//   node scripts/backfill-content-refs.js --apply    (writes refs, creates the unique ref index)
//
// Safety
//   - Only the new `ref` field is written; nothing else changes, nothing is deleted.
//   - Each write is conditional on `ref` still missing, so rerunning is harmless
//     and an item given a ref on read by the API in the meantime is not overwritten.
//   - Optional: the API also assigns a missing ref the first time an item is read.
//   - Rollback: db.<collection>.updateMany({}, { $unset: { ref: '' } }) and drop the ref_1 index.
require('dotenv').config();
const mongoose = require('mongoose');
const { connectDatabase } = require('../config/database');
const { Announcement, Article, Event, newContentRef } = require('../models/Content');

async function main() {
  const apply = process.argv.includes('--apply');
  await connectDatabase();
  for (const Model of [Announcement, Article, Event]) {
    const missing = await Model.find({ ref: { $exists: false } }).select('_id').lean();
    console.log(`${Model.modelName}: ${missing.length} item(s) without a ref.`);
    if (!apply) continue;
    let written = 0;
    for (const { _id } of missing) {
      const r = await Model.updateOne({ _id, ref: { $exists: false } }, { $set: { ref: newContentRef() } });
      written += r.modifiedCount;
    }
    // createIndexes only adds missing indexes; it never drops existing ones.
    await Model.createIndexes();
    console.log(`  ${written} written; ref index ensured.`);
  }
  console.log(apply ? 'Done.' : 'Run again with --apply to write these changes.');
  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
