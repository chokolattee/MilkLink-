const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

// FCM registration tokens for push notifications. A token belongs to the
// last user who registered it (shared phones switch owners on login).
const deviceTokenSchema = new Schema(
  {
    user: { type: ObjectId, ref: 'User', required: true, index: true },
    token: { type: String, required: true, unique: true, maxlength: 4096 },
    platform: { type: String, enum: ['android', 'web', 'ios'], required: true },
    lastSeenAt: { type: Date, default: Date.now },
  },
  { timestamps: true }
);

baseToJSON(deviceTokenSchema, ['token']);

module.exports = mongoose.model('DeviceToken', deviceTokenSchema);
