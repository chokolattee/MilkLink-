const argon2 = require('argon2');

const HASH_OPTIONS = { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 };

// Hash of a random string, used to equalize timing when the username is unknown.
let dummyHashPromise = null;

async function hashPassword(plain) {
  return argon2.hash(plain, HASH_OPTIONS);
}

async function verifyPassword(hash, plain) {
  try {
    return await argon2.verify(hash, plain);
  } catch {
    return false;
  }
}

async function burnVerifyTime(plain) {
  if (!dummyHashPromise) dummyHashPromise = hashPassword('milklink-timing-equalizer');
  await verifyPassword(await dummyHashPromise, plain);
}

/** Returns a list of unmet requirements (empty when the password is acceptable). */
function passwordProblems(password, { username } = {}) {
  const problems = [];
  if (typeof password !== 'string' || password.length < 10) problems.push('at least 10 characters');
  if (typeof password === 'string') {
    if (password.length > 128) problems.push('at most 128 characters');
    if (!/[a-z]/.test(password)) problems.push('a lowercase letter');
    if (!/[A-Z]/.test(password)) problems.push('an uppercase letter');
    if (!/\d/.test(password)) problems.push('a number');
    if (username && password.toLowerCase().includes(username.toLowerCase())) problems.push('must not contain the username');
  }
  return problems;
}

module.exports = { hashPassword, verifyPassword, burnVerifyTime, passwordProblems };
