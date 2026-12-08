// Multipart parsing into memory. Files go straight to Cloudinary from the
// buffer; nothing is written to the backend disk.
const multer = require('multer');
const ApiError = require('../utils/ApiError');
const { MAX_UPLOAD_BYTES } = require('../config/fileCategories');

const ALLOWED_DECLARED = new Set(['application/pdf', 'image/jpeg', 'image/png', 'image/webp']);

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: MAX_UPLOAD_BYTES, files: 12, fields: 20, fieldSize: 256 * 1024 },
  fileFilter(req, file, cb) {
    if (!ALLOWED_DECLARED.has(file.mimetype)) return cb(ApiError.badRequest(`File type not allowed: ${file.mimetype}`));
    return cb(null, true);
  },
});

/** Converts multer errors into API errors. */
function handleUpload(middleware) {
  return (req, res, next) =>
    middleware(req, res, (err) => {
      if (!err) return next();
      if (err instanceof multer.MulterError) {
        const message = err.code === 'LIMIT_FILE_SIZE' ? 'File is too large' : `Upload error: ${err.message}`;
        return next(ApiError.badRequest(message, [{ field: err.field, message: err.code }]));
      }
      return next(err);
    });
}

module.exports = { upload, handleUpload };
