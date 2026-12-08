// Announcement, Article and Event models.
const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const AUDIENCES = ['All', 'Donor', 'Recipient', 'Staff', 'Public'];

const announcementSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 200 },
    content: { type: String, required: true, maxlength: 20000 },
    coverImage: { type: ObjectId, ref: 'File', default: null },
    publicationDate: { type: Date, default: null },
    targetAudience: [{ type: String, enum: AUDIENCES }],
    status: { type: String, enum: statuses.contentStatuses, default: 'Draft' },
    createdBy: { type: ObjectId, ref: 'User', required: true },
    // Set by the background job once the audience has been notified.
    notifiedAt: { type: Date, default: null },
  },
  { timestamps: true }
);
announcementSchema.index({ status: 1, publicationDate: -1 });
baseToJSON(announcementSchema);

const articleSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 200 },
    content: { type: String, required: true, maxlength: 50000 },
    coverImage: { type: ObjectId, ref: 'File', default: null },
    category: { type: String, trim: true, maxlength: 80 },
    author: { type: ObjectId, ref: 'User', required: true },
    publicationDate: { type: Date, default: null },
    status: { type: String, enum: statuses.contentStatuses, default: 'Draft' },
    attachments: [{ type: ObjectId, ref: 'File' }],
  },
  { timestamps: true }
);
articleSchema.index({ status: 1, publicationDate: -1, category: 1 });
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
    coverImage: { type: ObjectId, ref: 'File', default: null },
    date: { type: Date, required: true },
    time: { type: String, match: /^([01]\d|2[0-3]):[0-5]\d$/ },
    venue: { type: String, required: true, maxlength: 300 },
    registrationDeadline: Date,
    participantLimit: { type: Number, min: 0, default: null },
    registrationStatus: { type: String, enum: ['Open', 'Closed'], default: 'Open' },
    status: { type: String, enum: statuses.contentStatuses, default: 'Draft' },
    participants: { type: [participantSchema], default: [] },
    createdBy: { type: ObjectId, ref: 'User', required: true },
  },
  { timestamps: true }
);
eventSchema.index({ date: 1, status: 1 });
baseToJSON(eventSchema);

module.exports = {
  Announcement: mongoose.model('Announcement', announcementSchema),
  Article: mongoose.model('Article', articleSchema),
  Event: mongoose.model('Event', eventSchema),
  AUDIENCES,
};
