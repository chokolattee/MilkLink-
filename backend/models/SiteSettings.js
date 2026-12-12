// UI-2: public website text that only admins can edit (About, process, eligibility, FAQ, contact).
// MilkLink ships with these empty; the milk bank enters its official wording.
// A single document, keyed "site".
const mongoose = require('mongoose');
const { Schema, ObjectId } = require('./common');

const SECTION_KEYS = ['about', 'mission', 'vision', 'donationInfo', 'donationProcess', 'recipientProcess', 'donorEligibility', 'recipientEligibility'];

const siteSettingsSchema = new Schema(
  {
    key: { type: String, default: 'site', unique: true, immutable: true },
    sections: {
      about: { type: String, maxlength: 10000, default: '' },
      mission: { type: String, maxlength: 2000, default: '' },
      vision: { type: String, maxlength: 2000, default: '' },
      donationInfo: { type: String, maxlength: 10000, default: '' },
      donationProcess: { type: String, maxlength: 10000, default: '' },
      recipientProcess: { type: String, maxlength: 10000, default: '' },
      donorEligibility: { type: String, maxlength: 10000, default: '' },
      recipientEligibility: { type: String, maxlength: 10000, default: '' },
    },
    faqs: {
      type: [
        {
          _id: false,
          question: { type: String, required: true, trim: true, maxlength: 300 },
          answer: { type: String, required: true, maxlength: 3000 },
        },
      ],
      default: [],
    },
    contact: {
      address: { type: String, trim: true, maxlength: 300, default: '' },
      phone: { type: String, trim: true, maxlength: 60, default: '' },
      email: { type: String, trim: true, maxlength: 254, default: '' },
      hours: { type: String, trim: true, maxlength: 200, default: '' },
    },
    footerNote: { type: String, trim: true, maxlength: 500, default: '' },
    updatedBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true, versionKey: false }
);

module.exports = mongoose.model('SiteSettings', siteSettingsSchema);
module.exports.SECTION_KEYS = SECTION_KEYS;
