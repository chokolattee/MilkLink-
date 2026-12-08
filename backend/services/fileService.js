const crypto = require('crypto');
const { File } = require('../models');
const ApiError = require('../utils/ApiError');
const { categories } = require('../config/fileCategories');
const { detectMime, EXTENSIONS, safeFilename } = require('../utils/fileSignature');
const storage = require('./storageService');

/**
 * Checks size, real type (magic bytes) and declared type against the category.
 * fileLike: { buffer, size, mimetype, originalname } as produced by multer.
 */
function assertAllowed(fileLike, category, field = 'file') {
  const cfg = categories[category];
  if (!cfg) throw ApiError.badRequest(`Unknown document category: ${category}`);
  if (!fileLike || !Buffer.isBuffer(fileLike.buffer) || fileLike.buffer.length === 0) {
    throw ApiError.badRequest(`${field}: file is empty`);
  }
  if (fileLike.buffer.length > cfg.maxBytes) {
    throw ApiError.badRequest(`${field}: file exceeds ${Math.round(cfg.maxBytes / 1024)} KB`);
  }
  const detected = detectMime(fileLike.buffer);
  if (!detected || !cfg.mimes.includes(detected)) {
    throw ApiError.badRequest(`${field}: file type not allowed for ${category}`);
  }
  if (fileLike.mimetype && fileLike.mimetype !== detected) {
    throw ApiError.badRequest(`${field}: file content does not match its declared type`);
  }
  return detected;
}

/**
 * Uploads a validated file to Cloudinary. publicId should be deterministic for
 * retry-safe operations; otherwise a random UUID is used (never the client name).
 */
async function uploadToCloud(fileLike, category, { publicId, overwrite = false, field } = {}) {
  const mimeType = assertAllowed(fileLike, category, field);
  const cfg = categories[category];
  const resourceType = mimeType.startsWith('image/') ? 'image' : 'raw';
  let id = publicId || crypto.randomUUID();
  if (resourceType === 'raw' && !id.endsWith(`.${EXTENSIONS[mimeType]}`)) id = `${id}.${EXTENSIONS[mimeType]}`;
  const deliveryType = cfg.sensitive ? 'authenticated' : 'upload';

  const result = await storage.uploadBuffer(fileLike.buffer, {
    folder: cfg.folder,
    publicId: id,
    resourceType,
    deliveryType,
    overwrite,
  });

  return {
    publicId: result.public_id,
    secureUrl: result.secure_url,
    resourceType,
    deliveryType,
    format: result.format || EXTENSIONS[mimeType],
    mimeType,
    originalFilename: safeFilename(fileLike.originalname),
    bytes: result.bytes ?? fileLike.buffer.length,
    category,
    sensitive: cfg.sensitive,
  };
}

function fileDoc(upload, { uploadedBy = null, related = null, protectedRecord = false } = {}) {
  return { ...upload, uploadedBy, related: related || { model: null, id: null }, protectedRecord };
}

/** Best-effort removal of uploads whose database write failed. */
async function cleanupCloud(uploads) {
  await Promise.all(
    uploads.map((u) =>
      storage.destroy(u).catch((err) => console.error('Cloudinary cleanup failed:', u.publicId, err.message))
    )
  );
}

/** Upload + metadata record. Removes the Cloudinary asset if the DB write fails. */
async function createFile(fileLike, category, meta = {}, uploadOptions = {}) {
  const upload = await uploadToCloud(fileLike, category, uploadOptions);
  try {
    return await File.create(fileDoc(upload, meta));
  } catch (err) {
    await cleanupCloud([upload]);
    throw err;
  }
}

/** Soft-deletes the record and removes the asset. Protected records are refused. */
async function deleteFile(file, actor) {
  if (file.protectedRecord) {
    throw ApiError.conflict('This document is part of an official record and cannot be deleted');
  }
  if (file.deletedAt) return file;
  await storage.destroy(file);
  file.deletedAt = new Date();
  file.deletedBy = actor ? actor._id : null;
  await file.save();
  return file;
}

module.exports = { assertAllowed, uploadToCloud, fileDoc, cleanupCloud, createFile, deleteFile };
