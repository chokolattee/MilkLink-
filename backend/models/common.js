// Reusable schema pieces and helpers shared by several models.
const mongoose = require('mongoose');

const { Schema } = mongoose;
const ObjectId = Schema.Types.ObjectId;

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

const optionalEmail = {
  type: String,
  trim: true,
  lowercase: true,
  maxlength: 254,
  default: null,
  validate: { validator: (v) => v == null || v === '' || EMAIL_RE.test(v), message: 'Invalid email address' },
};

const statusHistorySchema = new Schema(
  {
    from: String,
    to: { type: String, required: true },
    by: { type: ObjectId, ref: 'User' },
    at: { type: Date, default: Date.now },
    note: { type: String, maxlength: 1000 },
  },
  { _id: false }
);

const childSchema = new Schema(
  {
    name: { type: String, required: true, trim: true, maxlength: 150 },
    dateOfBirth: { type: Date, required: true },
    sex: { type: String, enum: ['Male', 'Female'], required: true },
    birthWeightKg: { type: Number, required: true, min: 0.2, max: 8 },
    gestationWeeks: { type: Number, required: true, min: 20, max: 45 },
    dateRegistered: { type: Date, default: Date.now },
  },
  { _id: true }
);

function computeAge(dateOfBirth, now = new Date()) {
  if (!dateOfBirth) return null;
  const dob = new Date(dateOfBirth);
  let age = now.getFullYear() - dob.getFullYear();
  const m = now.getMonth() - dob.getMonth();
  if (m < 0 || (m === 0 && now.getDate() < dob.getDate())) age -= 1;
  return age;
}

// Removes internal fields from every JSON response.
function baseToJSON(schema, hidden = []) {
  schema.set('toJSON', {
    virtuals: true,
    transform(doc, ret) {
      delete ret.__v;
      delete ret.id;
      for (const key of hidden) delete ret[key];
      return ret;
    },
  });
}

module.exports = { Schema, ObjectId, EMAIL_RE, optionalEmail, statusHistorySchema, childSchema, computeAge, baseToJSON };
