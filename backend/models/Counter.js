const mongoose = require('mongoose');
const { Schema } = require('./common');

// Atomic sequence per prefix and year, used for human-readable reference numbers.
const counterSchema = new Schema({ _id: String, seq: { type: Number, default: 0 } }, { versionKey: false });

counterSchema.statics.next = async function next(prefix, session) {
  const year = new Date().getFullYear();
  const doc = await this.findOneAndUpdate(
    { _id: `${prefix}-${year}` },
    { $inc: { seq: 1 } },
    { upsert: true, returnDocument: 'after', session }
  );
  return `${prefix}-${year}-${String(doc.seq).padStart(6, '0')}`;
};

module.exports = mongoose.model('Counter', counterSchema);
