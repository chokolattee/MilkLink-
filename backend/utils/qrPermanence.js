// QR permanence guard for donor/recipient profiles (User) and milk batches.
//
// A QR token is issued once and stays with its record for life. It may only be
// filled in where none exists (creation, or a legacy record without one); it is
// never replaced, cleared or moved to another record. Unique indexes stop two
// records sharing a token; this plugin stops any update path from changing one.
//
// Allowed:
//   - a new document getting its first token (save of a new record);
//   - a fill-only update whose filter requires `qrToken: null`.
// Rejected:
//   - saving an existing document with a changed qrToken / qrTokenIssuedAt;
//   - any query update ($set, $unset, $rename, replacement) touching those
//     fields without the fill-only filter, and any bulk update touching them.
//
// The migration script fills missing tokens through the raw driver with the
// same `qrToken: null` filter, so it never overwrites an existing token either.
const ApiError = require('./ApiError');

const QR_FIELDS = ['qrToken', 'qrTokenIssuedAt'];

const rejected = () => new ApiError(409, 'QR_PERMANENT', 'A QR code is permanent and cannot be replaced, changed or reassigned');

/** True when an update document writes to one of the QR fields. */
function touchesQr(update) {
  if (!update || typeof update !== 'object') return false;
  const hit = (obj) => obj && typeof obj === 'object' && Object.keys(obj).some((k) => QR_FIELDS.includes(k.split('.')[0]));
  if (hit(update)) return true; // replacement document or bare-field update
  return Object.keys(update)
    .filter((op) => op.startsWith('$'))
    .some((op) => {
      if (op === '$rename') return Object.entries(update[op] || {}).some(([from, to]) => QR_FIELDS.includes(from) || QR_FIELDS.includes(String(to)));
      return hit(update[op]);
    });
}

/** Fill-only: the filter must match only records that have no token yet. */
function isFillOnly(filter, update) {
  if (!filter || filter.qrToken !== null) return false;
  // Filling may set the token and its date; it may never unset or rename them.
  return !['$unset', '$rename'].some((op) => update && update[op] && Object.keys(update[op]).some((k) => QR_FIELDS.includes(k.split('.')[0])));
}

/** Throws unless a query update leaves the QR fields alone or only fills a missing token. */
function assertQrUpdateAllowed(filter, update, { many = false } = {}) {
  if (!touchesQr(update)) return;
  if (!many && isFillOnly(filter, update)) return;
  throw rejected();
}

function qrPermanence(schema) {
  // Document saves: a new record may receive its first token; an existing one
  // may never change it (loaded with or without the hidden field).
  schema.pre('validate', function guardQrToken() {
    if (this.isNew) return;
    if (QR_FIELDS.some((f) => this.isModified(f))) throw rejected();
  });

  const single = ['updateOne', 'findOneAndUpdate', 'replaceOne', 'findOneAndReplace'];
  for (const op of single) {
    schema.pre(op, function guardQrQuery() {
      assertQrUpdateAllowed(this.getFilter(), this.getUpdate());
    });
  }
  schema.pre('updateMany', function guardQrBulk() {
    assertQrUpdateAllowed(this.getFilter(), this.getUpdate(), { many: true });
  });
}

module.exports = { qrPermanence, assertQrUpdateAllowed, touchesQr, QR_FIELDS };
