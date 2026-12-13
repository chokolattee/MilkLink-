// Announcement, Article and Event models.
const crypto = require('crypto');
const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');
const { CONTENT_AUDIENCES } = require('../utils/contentRules');

// Public, All, Donor, Recipient, Staff, Admin. See utils/contentRules.js for who sees what.
const AUDIENCES = CONTENT_AUDIENCES;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;

// Fields shared by every content type: classification, audience and the
// management trail (who created, last edited, published and archived it).
// coverImage points at a File record, which holds the Cloudinary public ID,
// secure URL, format, size and original name of the upload.
const shared = {
  // Opaque public reference used in page URLs and shared links instead of the
  // database _id: 128 random bits, base64url (22 characters), not derived from
  // the _id, so it reveals nothing and cannot be enumerated. Set on create;
  // older items get one from scripts/backfill-content-refs.js or on first read.
  ref: { type: String, default: undefined },
  coverImage: { type: ObjectId, ref: 'File', default: null },
  // Gallery images shown in the content details, in display order. Each is its
  // own File record (Cloudinary upload), separate from the cover image.
  images: { type: [{ type: ObjectId, ref: 'File' }], default: [] },
  category: { type: String, trim: true, maxlength: 80, default: null },
  tags: { type: [{ type: String, trim: true, maxlength: 40 }], default: [] },
  targetAudience: [{ type: String, enum: AUDIENCES }],
  status: { type: String, enum: statuses.contentStatuses, default: 'Draft' },
  publicationDate: { type: Date, default: null },
  updatedBy: { type: ObjectId, ref: 'User', default: null },
  publishedBy: { type: ObjectId, ref: 'User', default: null },
  archivedAt: { type: Date, default: null },
  archivedBy: { type: ObjectId, ref: 'User', default: null },
};

const announcementSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 200 },
    content: { type: String, required: true, maxlength: 20000 },
    ...shared,
    createdBy: { type: ObjectId, ref: 'User', required: true },
    // Set by the background job once the audience has been notified.
    notifiedAt: { type: Date, default: null },
  },
  { timestamps: true }
);
announcementSchema.index({ status: 1, publicationDate: -1 });
announcementSchema.index({ status: 1, targetAudience: 1, category: 1 });
announcementSchema.index({ tags: 1 });
baseToJSON(announcementSchema);

const articleSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 200 },
    // Short description shown on cards and lists.
    summary: { type: String, trim: true, maxlength: 500, default: '' },
    content: { type: String, required: true, maxlength: 50000 },
    ...shared,
    author: { type: ObjectId, ref: 'User', required: true },
    attachments: [{ type: ObjectId, ref: 'File' }],
    // Set by the background job once the audience has been told about the article.
    notifiedAt: { type: Date, default: null },
  },
  { timestamps: true }
);
articleSchema.index({ status: 1, publicationDate: -1, category: 1 });
articleSchema.index({ status: 1, targetAudience: 1 });
articleSchema.index({ tags: 1 });
baseToJSON(articleSchema);

const participantSchema = new Schema({
  user: { type: ObjectId, ref: 'User', required: true },
  registeredAt: { type: Date, default: Date.now },
  status: { type: String, enum: ['Registered', 'Cancelled'], default: 'Registered' },
  attendance: { type: String, enum: ['Pending', 'Attended', 'Absent'], default: 'Pending' },
  attendanceMarkedBy: { type: ObjectId, ref: 'User' },
});

const eventSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 200 },
    description: { type: String, required: true, maxlength: 20000 },
    ...shared,
    date: { type: Date, required: true },
    // Start time (kept as "time" so existing events and clients keep working).
    time: { type: String, match: TIME },
    endTime: { type: String, match: TIME, default: null },
    venue: { type: String, required: true, maxlength: 300 },
    registrationDeadline: Date,
    participantLimit: { type: Number, min: 0, default: null },
    registrationStatus: { type: String, enum: ['Open', 'Closed'], default: 'Open' },
    participants: { type: [participantSchema], default: [] },
    createdBy: { type: ObjectId, ref: 'User', required: true },
  },
  { timestamps: true }
);
eventSchema.index({ date: 1, status: 1 });
eventSchema.index({ status: 1, targetAudience: 1, category: 1 });
eventSchema.index({ tags: 1 });
baseToJSON(eventSchema);

/** A new opaque content reference. */
const newContentRef = () => crypto.randomBytes(16).toString('base64url');
const CONTENT_REF = /^[A-Za-z0-9_-]{22}$/;

for (const schema of [announcementSchema, articleSchema, eventSchema]) {
  schema.index({ ref: 1 }, { unique: true, sparse: true });
  schema.pre('validate', function setRef(next) {
    if (!this.ref) this.ref = newContentRef();
    next();
  });
}

module.exports = {
  newContentRef,
  CONTENT_REF,
  Announcement: mongoose.model('Announcement', announcementSchema),
  Article: mongoose.model('Article', articleSchema),
  Event: mongoose.model('Event', eventSchema),
  AUDIENCES,
};
