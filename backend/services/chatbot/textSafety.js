// Pure text helpers for the assistant (no config or database), so they can be unit tested.

/** Removes control and zero-width characters and the assistant's own delimiter tags. */
function clean(text) {
  return String(text)
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF]/g, '')
    .replace(/<\/?\s*(reference|user_message|system)[^>]*>/gi, '')
    .trim();
}

module.exports = { clean };
