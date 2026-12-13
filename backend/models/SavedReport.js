const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');

// A report a Staff or Admin account saved. Only the definition is stored
// (report, filters, period, format), never a file copy: opening it rebuilds
// the file from live records through the normal export path, so no duplicate
// files are kept and every download is checked against current access.
// Visible only to the account that saved it.
const savedReportSchema = new Schema(
  {
    owner: { type: ObjectId, ref: 'User', required: true, index: true },
    key: { type: String, required: true, trim: true, maxlength: 60 },
    title: { type: String, required: true, trim: true, maxlength: 150 },
    category: { type: String, trim: true, maxlength: 60 },
    // Filters as sent (from/to plus the report's own filters).
    filters: { type: Schema.Types.Mixed, default: {} },
    format: { type: String, enum: ['pdf', 'xlsx', 'csv'], required: true },
    rangeFrom: Date,
    rangeTo: Date,
    rows: Number,
    generatedAt: { type: Date, default: Date.now },
  },
  { timestamps: true }
);

savedReportSchema.index({ owner: 1, createdAt: -1 });

baseToJSON(savedReportSchema);

module.exports = mongoose.model('SavedReport', savedReportSchema);
