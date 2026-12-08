// Thin wrapper over the Cloudinary SDK. Only this module talks to Cloudinary.
const cloudinary = require('../config/cloudinary');
const env = require('../config/env');

/** Uploads a buffer. deliveryType 'authenticated' makes the asset private. */
function uploadBuffer(buffer, { folder, publicId, resourceType, deliveryType, overwrite = false }) {
  return new Promise((resolve, reject) => {
    const stream = cloudinary.uploader.upload_stream(
      {
        folder,
        public_id: publicId,
        resource_type: resourceType,
        type: deliveryType,
        overwrite,
        invalidate: overwrite,
        use_filename: false,
        unique_filename: false,
      },
      (err, result) => (err ? reject(new Error(err.message || 'Cloudinary upload failed')) : resolve(result))
    );
    stream.end(buffer);
  });
}

/**
 * Time-limited link for a private asset, signed with the API secret.
 * Public (non-sensitive) assets return their normal URL.
 */
function accessUrl(file, { attachment = false, expiresInSeconds = env.signedUrlTtlSeconds } = {}) {
  if (file.deliveryType === 'upload') return { url: file.secureUrl, expiresAt: null };
  const expiresAt = Math.floor(Date.now() / 1000) + expiresInSeconds;
  const url = cloudinary.utils.private_download_url(file.publicId, file.format || '', {
    resource_type: file.resourceType,
    type: file.deliveryType,
    expires_at: expiresAt,
    attachment,
  });
  return { url, expiresAt: new Date(expiresAt * 1000) };
}

async function destroy(file) {
  return cloudinary.uploader.destroy(file.publicId, {
    resource_type: file.resourceType,
    type: file.deliveryType,
    invalidate: true,
  });
}

/** Downloads a stored asset into memory (used to embed signatures into PDFs). */
async function downloadBuffer(file) {
  const { url } = accessUrl(file, { expiresInSeconds: 120 });
  const res = await fetch(url);
  if (!res.ok) throw new Error(`Cloudinary download failed with status ${res.status}`);
  return Buffer.from(await res.arrayBuffer());
}

module.exports = { uploadBuffer, accessUrl, destroy, downloadBuffer };
