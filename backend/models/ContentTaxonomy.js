// Configurable content categories and tags. Content items store the names, so
// readers can filter by them; this collection is the list managers pick from.
const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

const contentTaxonomySchema = new Schema(
  {
    kind: { type: String, enum: ['category', 'tag'], required: true },
    name: { type: String, required: true, trim: true, maxlength: 80 },
    // Lower-case name; unique per kind so "Breastfeeding" and "breastfeeding" are one entry.
    key: { type: String, required: true, maxlength: 80 },
    active: { type: Boolean, default: true },
    createdBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true }
);
contentTaxonomySchema.index({ kind: 1, key: 1 }, { unique: true });
baseToJSON(contentTaxonomySchema);

module.exports = mongoose.model('ContentTaxonomy', contentTaxonomySchema);
