const crypto = require('crypto');

// No 0/O, 1/l/I: temporary passwords are often read aloud or copied from paper.
const UPPER = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
const LOWER = 'abcdefghijkmnopqrstuvwxyz';
const DIGITS = '23456789';
const ALL = UPPER + LOWER + DIGITS;

const pick = (set) => set[crypto.randomInt(set.length)];

/** Cryptographically random temporary password with upper, lower and digit. */
function generateTempPassword(length = 12) {
  const chars = [pick(UPPER), pick(LOWER), pick(DIGITS)];
  while (chars.length < length) chars.push(pick(ALL));
  for (let i = chars.length - 1; i > 0; i -= 1) {
    const j = crypto.randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

/** Username base from a person's name, e.g. "Maria dela Cruz" -> "mdelacruz". */
function usernameBase(firstName, lastName) {
  const clean = (s) =>
    String(s || '')
      .normalize('NFD')
      .replace(/[̀-ͯ]/g, '')
      .toLowerCase()
      .replace(/[^a-z0-9]/g, '');
  const base = `${clean(firstName).slice(0, 1)}${clean(lastName)}`.slice(0, 30);
  return base.length >= 3 ? base : `user${base}`;
}

/** Appends random digits until isTaken(username) resolves false. */
async function generateUniqueUsername(firstName, lastName, isTaken) {
  const base = usernameBase(firstName, lastName);
  for (let attempt = 0; attempt < 20; attempt += 1) {
    const candidate = `${base}${crypto.randomInt(1000, 10000)}`;
    // eslint-disable-next-line no-await-in-loop
    if (!(await isTaken(candidate))) return candidate;
  }
  throw new Error('Could not generate a unique username');
}

module.exports = { generateTempPassword, usernameBase, generateUniqueUsername };
