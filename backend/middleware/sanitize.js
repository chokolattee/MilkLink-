// NoSQL-injection guard. Express 5 makes req.query read-only, so instead of
// rewriting input this rejects any request carrying operator-like keys.
const ApiError = require('../utils/ApiError');

function hasForbiddenKey(value, depth = 0) {
  if (depth > 20) return true;
  if (Array.isArray(value)) return value.some((v) => hasForbiddenKey(v, depth + 1));
  if (value && typeof value === 'object' && !Buffer.isBuffer(value)) {
    return Object.keys(value).some(
      (key) => key.startsWith('$') || key.includes('.') || key === '__proto__' || key === 'constructor' || key === 'prototype' || hasForbiddenKey(value[key], depth + 1)
    );
  }
  return false;
}

function rejectOperatorKeys(req, res, next) {
  if (hasForbiddenKey(req.body) || hasForbiddenKey(req.query) || hasForbiddenKey(req.params)) {
    return next(ApiError.badRequest('Request contains forbidden keys'));
  }
  return next();
}

module.exports = { rejectOperatorKeys, hasForbiddenKey };
