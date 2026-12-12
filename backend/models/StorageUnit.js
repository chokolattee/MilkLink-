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
    // Optional since fridge registration follows the simpler storage-type form.
    type: { type: String, enum: ['Freezer', 'Refrigerator'], default: 'Freezer' },
    purpose: {
      type: String,
      enum: ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General'],
      default: 'General',
    },
    // Unpasteurized units take collected milk at receiving; Pasteurized units hold
    // processed bottles. Units saved before this field existed derive it from purpose.
    storageType: {
      type: String,
      enum: ['Unpasteurized', 'Pasteurized'],
      default() {
        return this.purpose === 'PasteurizedStorage' ? 'Pasteurized' : 'Unpasteurized';
      },
    },
    // Where the unit stands inside the facility (room, shelf).
    location: { type: String, trim: true, maxlength: 150 },
    // Maximum capacity. Occupied and remaining capacity are never stored: they are
    // computed from the Inventory records held in the unit (storageUnitService.withCapacity).
    capacityMl: { type: Number, min: 0, default: null },
    // Written inside every receiving transaction so that two receipts into the same
    // unit conflict and one retries, instead of both passing the capacity check.
    lastReceivedAt: { type: Date, default: null },
    active: { type: Boolean, default: true },
    notes: { type: String, maxlength: 500 },
    createdBy: { type: ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

storageUnitSchema.index({ facility: 1, active: 1 });
baseToJSON(storageUnitSchema);

module.exports = mongoose.model('StorageUnit', storageUnitSchema);
