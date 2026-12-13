const mongoose = require('mongoose');
const ApiError = require('../utils/ApiError');
const { isProduction } = require('../config/env');

function notFound(req, res, next) {
  // Path only: the query string may hold search terms or a download code.
  next(ApiError.notFound(`Route not found: ${req.method} ${req.originalUrl.split('?')[0]}`));
}

// Central error handler. Never leaks stack traces or internals in production.
// eslint-disable-next-line no-unused-vars
function errorHandler(err, req, res, next) {
  let error = err;

  if (err instanceof mongoose.Error.ValidationError) {
    const details = Object.values(err.errors).map((e) => ({ field: e.path, message: e.message }));
    // Name the failing fields so the client never shows a bare "Validation failed".
    error = ApiError.badRequest(`Validation failed: ${details.map((d) => d.message).join('; ')}`.slice(0, 500), details);
  } else if (err instanceof mongoose.Error.CastError) {
    error = ApiError.badRequest(`Invalid value for ${err.path}`);
  } else if (err && err.code === 11000) {
    error = ApiError.conflict('Duplicate value', Object.keys(err.keyValue || {}));
  } else if (err && err.type === 'entity.too.large') {
    error = new ApiError(413, 'VALIDATION_ERROR', 'Request body too large');
  } else if (err && err.type === 'entity.parse.failed') {
    error = ApiError.badRequest('Malformed JSON body');
  }

  if (!(error instanceof ApiError)) {
    // Name, message and stack only: never the request, its body or headers.
    console.error(`[${req.method} ${req.originalUrl.split('?')[0]}]`, err && err.stack ? err.stack : String(err));
    error = new ApiError(500, 'INTERNAL_ERROR', 'An unexpected error occurred');
  }

  const body = { success: false, error: { code: error.code, message: error.message } };
  if (error.details) body.error.details = error.details;
  if (!isProduction && error.status === 500 && err.stack) body.error.stack = err.stack;

  res.status(error.status).json(body);
}

module.exports = { notFound, errorHandler };
