// Two-level RBAC: module access + actions, SuperAdmin-only bypass, migration mapping.
const p = require('../../utils/permissions');

const V = p.PERMISSIONS_VERSION;
const staff = (...grants) => ({ role: 'Staff', permissionsVersion: V, permissions: grants });
const admin = (...grants) => ({ role: 'Admin', permissionsVersion: V, permissions: grants });

describe('module access and actions', () => {
  test('SuperAdmin passes every check', () => {
    expect(p.hasPermission({ role: 'SuperAdmin' }, 'content:delete')).toBe(true);
    expect(p.hasPermission({ role: 'SuperAdmin' }, 'users:assign')).toBe(true);
  });

  test('donor and recipient accounts never pass', () => {
    expect(p.hasPermission({ role: 'User', permissionsVersion: V, permissions: ['content', 'content:view'] }, 'content:view')).toBe(false);
  });

  test('an action needs its module', () => {
    expect(p.hasPermission(staff('content:archive'), 'content:archive')).toBe(false);
    expect(p.hasPermission(staff('content', 'content:archive'), 'content:archive')).toBe(true);
  });

  test('module access alone grants no action', () => {
    expect(p.hasPermission(staff('content'), 'content')).toBe(true);
    expect(p.hasPermission(staff('content'), 'content:view')).toBe(false);
  });

  test('view does not imply edit, delete or approve', () => {
    const u = staff('batches', 'batches:view');
    expect(p.hasPermission(u, 'batches:view')).toBe(true);
    for (const a of ['edit', 'delete', 'approve', 'create']) expect(p.hasPermission(u, `batches:${a}`)).toBe(false);
  });

  test('archive does not imply delete or publish', () => {
    const u = staff('content', 'content:view', 'content:archive');
    expect(p.hasPermission(u, 'content:archive')).toBe(true);
    expect(p.hasPermission(u, 'content:delete')).toBe(false);
    expect(p.hasPermission(u, 'content:publish')).toBe(false);
  });

  test('migrated Admin is restricted to assigned grants', () => {
    const a = admin('donors', 'donors:view');
    expect(p.hasPermission(a, 'donors:view')).toBe(true);
    expect(p.hasPermission(a, 'donors:archive')).toBe(false);
    expect(p.hasPermission(a, 'users:view')).toBe(false);
  });

  test('Account Settings is always available to staff and admin accounts', () => {
    expect(p.hasPermission(staff(), 'account:view')).toBe(true);
  });
});

describe('legacy names and migration', () => {
  test('unmigrated Admin keeps full access', () => {
    expect(p.hasPermission({ role: 'Admin', permissions: [] }, 'users:assign')).toBe(true);
    expect(p.migratedGrants('Admin', [])).toEqual(p.ALL_GRANTS);
  });

  test('unmigrated Staff keep their old module access', () => {
    const old = { role: 'Staff', permissions: ['collection.manage'] };
    expect(p.hasPermission(old, 'schedules:assign')).toBe(true);
    expect(p.hasPermission(old, 'content:view')).toBe(false);
  });

  test('migration adds the module for every mapped action', () => {
    const g = p.migratedGrants('Staff', ['content.manage']);
    expect(g).toEqual(expect.arrayContaining(['content', 'content:view', 'content:archive']));
    expect(g).not.toContain('content:delete');
  });

  test('legacy names still work in service checks', () => {
    expect(p.hasPermission(staff('donors', 'donors:view'), 'donors.manage')).toBe(true);
    expect(p.hasPermission(staff('content', 'content:view'), 'donors.manage')).toBe(false);
  });

  test('effectiveGrants drops actions whose module is missing', () => {
    expect(p.effectiveGrants(['donors:view', 'content', 'content:view'])).toEqual(['content', 'content:view']);
  });

  test('every legacy grant exists in the catalogue', () => {
    for (const { runtime, migrate } of Object.values(p.LEGACY)) {
      for (const g of [...runtime, ...migrate]) expect(p.ALL_GRANTS).toContain(g);
    }
  });
});
