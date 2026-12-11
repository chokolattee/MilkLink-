const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

// A milk collection outpost. Schedules, donations and staff scopes still store
// the outpost *name* as text (unchanged since Phase 5), so this list is the
// managed source of names that staff pick from. Outposts are deactivated, never deleted.
const outpostSchema = new Schema(
  {
    name: { type: String, required: true, unique: true, trim: true, maxlength: 100 },
    barangay: { type: String, trim: true, maxlength: 100 },
    address: { type: String, trim: true, maxlength: 300 },
    contactPerson: { type: String, trim: true, maxlength: 150 },
    contactNumber: { type: String, trim: true, maxlength: 20 },
    operatingDays: { type: [String], default: [] }, // e.g. ['Mon', 'Wed', 'Fri']
    operatingHours: { type: String, trim: true, maxlength: 60 }, // e.g. '8:00 AM - 12:00 PM'
    assignedPersonnel: [{ type: ObjectId, ref: 'User' }],
    // Demo records for setup and training. Their addresses and contacts are not
    // verified and must never be shown as official locations.
    isSample: { type: Boolean, default: false },
    active: { type: Boolean, default: true },
    notes: { type: String, maxlength: 500 },
    createdBy: { type: ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

baseToJSON(outpostSchema);

module.exports = mongoose.model('Outpost', outpostSchema);
