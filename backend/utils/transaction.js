const mongoose = require('mongoose');

/**
 * Runs fn(session) in a MongoDB transaction (requires a replica set).
 * The callback may be retried on transient errors, so keep it free of
 * external side effects such as Cloudinary uploads.
 */
async function withTransaction(fn) {
  const session = await mongoose.startSession();
  try {
    let result;
    await session.withTransaction(async () => {
      result = await fn(session);
    });
    return result;
  } finally {
    await session.endSession();
  }
}

module.exports = { withTransaction };
