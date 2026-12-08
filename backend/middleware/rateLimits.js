const { rateLimit, ipKeyGenerator } = require('express-rate-limit');

const common = { standardHeaders: 'draft-7', legacyHeaders: false };
const message = { success: false, error: { code: 'RATE_LIMITED', message: 'Too many requests. Try again later.' } };

const apiLimiter = rateLimit({ ...common, windowMs: 15 * 60 * 1000, limit: 600, message });

// Per IP + username, so one attacker cannot lock out every account from one IP
// and one account cannot be brute-forced from rotating usernames.
const loginLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60 * 1000,
  limit: 10,
  message,
  keyGenerator: (req) => `${ipKeyGenerator(req.ip)}:${String(req.body?.username || '').toLowerCase().slice(0, 40)}`,
});

const publicSubmissionLimiter = rateLimit({ ...common, windowMs: 60 * 60 * 1000, limit: 10, message });

const setupLimiter = rateLimit({ ...common, windowMs: 60 * 60 * 1000, limit: 5, message });

module.exports = { apiLimiter, loginLimiter, publicSubmissionLimiter, setupLimiter };
