const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

// Title and body must never contain medical details: they may appear in
// push previews and on lock screens.
const notificationSchema = new Schema(
  {
    user: { type: ObjectId, ref: 'User', required: true },
    type: { type: String, required: true, maxlength: 60 },
    title: { type: String, required: true, maxlength: 150 },
    body: { type: String, maxlength: 500, default: '' },
    link: {
      entityType: { type: String, maxlength: 60, default: null },
      entityId: { type: ObjectId, default: null },
    },
    readAt: { type: Date, default: null },
    dedupeKey: { type: String, default: null },
  },
  { timestamps: true }
);

notificationSchema.index({ user: 1, readAt: 1, createdAt: -1 });
notificationSchema.index(
  { user: 1, dedupeKey: 1 },
  { unique: true, partialFilterExpression: { dedupeKey: { $type: 'string' } } }
);

baseToJSON(notificationSchema, ['dedupeKey']);

module.exports = mongoose.model('Notification', notificationSchema);
