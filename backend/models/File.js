const mongoose = require('mongoose');
const { Schema, ObjectId } = require('./common');
const { categories } = require('../config/fileCategories');

// Cloudinary metadata only. File contents never live in MongoDB.
const fileSchema = new Schema(
  {
    publicId: { type: String, required: true, unique: true },
    secureUrl: { type: String, required: true },
    resourceType: { type: String, enum: ['image', 'raw'], required: true },
    deliveryType: { type: String, enum: ['upload', 'authenticated'], required: true },
    format: { type: String, default: null },
    mimeType: { type: String, required: true },
    originalFilename: { type: String, maxlength: 255 },
    bytes: { type: Number, required: true, min: 0 },
    category: { type: String, enum: Object.keys(categories), required: true },
    sensitive: { type: Boolean, required: true },
    uploadedBy: { type: ObjectId, ref: 'User', default: null },
    related: {
      model: {
        type: String,
        enum: ['User', 'Donor', 'DonorApplication', 'Recipient', 'RecipientApplication', 'Request', 'Donation', 'Announcement', 'Article', 'Event', null],
        default: null,
      },
      id: { type: ObjectId, default: null },
    },
    // Part of a signed application or audit history: never deleted.
    protectedRecord: { type: Boolean, default: false },
    deletedAt: { type: Date, default: null },
    deletedBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true }
);

fileSchema.index({ 'related.model': 1, 'related.id': 1 });
fileSchema.index({ category: 1, createdAt: -1 });

// Never hand out the raw URL or Cloudinary internals of a private file.
fileSchema.set('toJSON', {
  transform(doc, ret) {
    delete ret.__v;
    delete ret.publicId;
    if (ret.sensitive) delete ret.secureUrl;
    return ret;
  },
});

module.exports = mongoose.model('File', fileSchema);
