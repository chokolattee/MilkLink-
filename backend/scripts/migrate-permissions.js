/* eslint-disable no-console */
// One-time migration of staff and admin permissions to the two-level format
// (module access + actions, shared/contracts/permissions.json).
//
//   node scripts/migrate-permissions.js            (dry run: prints what would change)
//   node scripts/migrate-permissions.js --apply    (writes the changes)
//
// What it does
//   Admin accounts  -> every module and action that exists today, so each
//                      existing admin keeps exactly the access they had (admins
//                      bypassed every check before). A SuperAdmin can narrow it later.
//   Staff accounts  -> each old module-level name ("donors.manage", ...) becomes
//                      the module access and actions listed under `legacy.<name>.migrate`
//                      in permissions.json. Grants already in the new format are kept.
//   SuperAdmin      -> unchanged (always full access, never stores permissions).
//   User accounts   -> unchanged (donors and recipients have no permissions).
//
// Safety
//   - Only `permissions` and `permissionsVersion` are written. No account is
//     deleted, and passwords, sessions, roles and statuses are not touched.
//   - Accounts already at permissionsVersion 2 are skipped, so running it again is harmless.
//   - Each write is conditional on the old value, so a concurrent edit is not overwritten.
//   - The previous list is saved in an audit log entry (action permissions.migrated).
//   - The server reads unconverted accounts as their converted set already
//     (utils/permissions.js grantList), so nobody is locked out before this runs.
//   - Rollback: each audit entry holds `before`; restore it and unset permissionsVersion.
require('dotenv').config();
const mongoose = require('mongoose');
const { connectDatabase } = require('../config/database');
const { migratedGrants, PERMISSIONS_VERSION } = require('../utils/permissions');

async function main() {
  const apply = process.argv.includes('--apply');
  await connectDatabase();
  const db = mongoose.connection.db;
  const users = db.collection('users');
  const auditLogs = db.collection('auditlogs');

  const pending = await users
    .find({ role: { $in: ['Staff', 'Admin'] }, permissionsVersion: { $ne: PERMISSIONS_VERSION } })
    .project({ username: 1, role: 1, permissions: 1 })
    .toArray();
  console.log(`${pending.length} staff/admin account(s) to convert.${apply ? '' : ' Dry run: nothing is written.'}`);

  const now = new Date();
  let written = 0;
  for (const u of pending) {
    const before = u.permissions || [];
    const after = migratedGrants(u.role, before);
    const modules = after.filter((g) => !g.includes(':'));
    console.log(`${u.username} (${u.role}): [${before.join(', ') || 'none'}] -> ${modules.length} module(s), ${after.length - modules.length} action(s)`);
    if (!apply) continue;

    const res = await users.updateOne(
      { _id: u._id, role: u.role, permissionsVersion: { $ne: PERMISSIONS_VERSION }, permissions: before },
      { $set: { permissions: after, permissionsVersion: PERMISSIONS_VERSION } }
    );
    if (res.modifiedCount !== 1) {
      console.log(`  skipped: ${u.username} changed while migrating; run again`);
      continue;
    }
    written += 1;
    await auditLogs.insertOne({
      actor: null,
      actorRole: 'System',
      action: 'permissions.migrated',
      entityType: 'User',
      entityId: u._id,
      details: { username: u.username, role: u.role, before, after },
      createdAt: now,
    });
  }

  const superAdmins = await users.countDocuments({ role: 'SuperAdmin' });
  console.log(`${superAdmins} SuperAdmin account(s): unchanged, full access.`);
  console.log(apply ? `Done. ${written} account(s) converted.` : 'Run again with --apply to write these changes.');
  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error(err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
