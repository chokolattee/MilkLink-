const { generateTempPassword, usernameBase, generateUniqueUsername } = require('../../utils/credentials');
const { passwordProblems, hashPassword, verifyPassword } = require('../../utils/passwords');
const { detectMime, safeFilename } = require('../../utils/fileSignature');
const { hasForbiddenKey } = require('../../middleware/sanitize');
const { hasPermission, needsActivation } = require('../../utils/permissions');
const { legal } = require('../../config/contracts');

describe('credentials', () => {
  test('temporary passwords meet the password policy', () => {
    for (let i = 0; i < 50; i += 1) {
      const pw = generateTempPassword();
      expect(pw).toHaveLength(12);
      expect(passwordProblems(pw)).toEqual([]);
    }
  });

  test('username base strips accents and spaces', () => {
    expect(usernameBase('María', 'dela Cruz')).toBe('mdelacruz');
  });

  test('unique username retries when taken', async () => {
    let calls = 0;
    const name = await generateUniqueUsername('Ana', 'Santos', async () => (calls += 1) < 3);
    expect(name).toMatch(/^asantos\d{4}$/);
    expect(calls).toBe(3);
  });
});

describe('passwords', () => {
  test('policy lists missing requirements', () => {
    expect(passwordProblems('short')).toEqual(expect.arrayContaining(['at least 10 characters', 'an uppercase letter', 'a number']));
  });

  test('argon2id hash verifies and never equals the plain text', async () => {
    const hash = await hashPassword('Correct1Horse');
    expect(hash).toMatch(/^\$argon2id\$/);
    expect(await verifyPassword(hash, 'Correct1Horse')).toBe(true);
    expect(await verifyPassword(hash, 'wrong')).toBe(false);
  });
});

describe('file signatures', () => {
  const pad = (b) => Buffer.concat([b, Buffer.alloc(16)]);
  test('detects real types', () => {
    expect(detectMime(pad(Buffer.from('%PDF-1.7')))).toBe('application/pdf');
    expect(detectMime(pad(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])))).toBe('image/png');
    expect(detectMime(pad(Buffer.from([0xff, 0xd8, 0xff, 0xe0])))).toBe('image/jpeg');
  });
  test('rejects disguised files', () => {
    expect(detectMime(pad(Buffer.from('<html><script>')))).toBeNull();
  });
  test('strips path traversal from filenames', () => {
    expect(safeFilename('../../etc/passwd')).toBe('passwd');
    expect(safeFilename('C:\\x\\a<b>.pdf')).toBe('a_b_.pdf');
  });
});

describe('injection guard', () => {
  test('flags operator and prototype keys', () => {
    expect(hasForbiddenKey({ username: { $ne: null } })).toBe(true);
    expect(hasForbiddenKey({ a: [{ 'b.c': 1 }] })).toBe(true);
    expect(hasForbiddenKey(JSON.parse('{"__proto__": {"x": 1}}'))).toBe(true);
    expect(hasForbiddenKey({ username: 'ana', nested: { ok: [1, 2] } })).toBe(false);
  });
});

describe('permissions', () => {
  test('admins bypass, staff need the permission, others never pass', () => {
    expect(hasPermission({ role: 'Admin' }, 'donors.manage')).toBe(true);
    expect(hasPermission({ role: 'Staff', permissions: ['donors.manage'] }, 'donors.manage')).toBe(true);
    expect(hasPermission({ role: 'Staff', permissions: [] }, 'donors.manage')).toBe(false);
    expect(hasPermission({ role: 'Donor', permissions: ['donors.manage'] }, 'donors.manage')).toBe(false);
  });

  test('activation needs password change and current legal versions', () => {
    const accepted = { version: legal.termsVersion };
    const privacy = { version: legal.privacyVersion };
    expect(needsActivation({ mustChangePassword: true, termsAcceptance: accepted, privacyAcceptance: privacy })).toBe(true);
    expect(needsActivation({ mustChangePassword: false, termsAcceptance: { version: 'OLD' }, privacyAcceptance: privacy })).toBe(true);
    expect(needsActivation({ mustChangePassword: false, termsAcceptance: accepted, privacyAcceptance: privacy })).toBe(false);
  });
});
