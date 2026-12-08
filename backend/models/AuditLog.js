const mongoose = require('mongoose');
const { Schema, ObjectId } = require('./common');

const auditLogSchema = new Schema(
  {
    actor: { type: ObjectId, ref: 'User', default: null },
    actorRole: { type: String, default: null },
    action: { type: String, required: true, maxlength: 80 },
    entityType: { type: String, maxlength: 60, default: null },
    entityId: { type: ObjectId, default: null },
    details: { type: Schema.Types.Mixed, default: {} },
    ip: { type: String, default: null },
    userAgent: { type: String, maxlength: 300, default: null },
  },
  { timestamps: { createdAt: true, updatedAt: false }, versionKey: false }
);

auditLogSchema.index({ createdAt: -1 });
auditLogSchema.index({ actor: 1, createdAt: -1 });
auditLogSchema.index({ entityType: 1, entityId: 1, createdAt: -1 });
auditLogSchema.index({ action: 1, createdAt: -1 });

// Append-only: block every update and delete through Mongoose.
function forbid() {
  throw new Error('Audit logs are append-only');
}
auditLogSchema.pre(
  ['updateOne', 'updateMany', 'findOneAndUpdate', 'replaceOne', 'findOneAndReplace', 'deleteOne', 'deleteMany', 'findOneAndDelete'],
  forbid
);
auditLogSchema.pre('save', function onlyInsert() {
  if (!this.isNew) forbid();
});

module.exports = mongoose.model('AuditLog', auditLogSchema);
