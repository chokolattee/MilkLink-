const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

// A freezer or refrigerator. "purpose" is the intended content; it guides staff
// but storage temperatures are not recorded here (they follow the official
// Pasig City Human Milk Bank protocol, not MilkLink defaults).
const storageUnitSchema = new Schema(
  {
    code: { type: String, required: true, unique: true, trim: true, uppercase: true, maxlength: 30 },
    name: { type: String, required: true, trim: true, maxlength: 100 },
    facility: { type: String, required: true, trim: true, maxlength: 100 },
    type: { type: String, enum: ['Freezer', 'Refrigerator'], required: true },
    purpose: {
      type: String,
      enum: ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General'],
      default: 'General',
    },
    active: { type: Boolean, default: true },
    notes: { type: String, maxlength: 500 },
    createdBy: { type: ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

storageUnitSchema.index({ facility: 1, active: 1 });
baseToJSON(storageUnitSchema);

module.exports = mongoose.model('StorageUnit', storageUnitSchema);
