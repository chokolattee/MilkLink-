require('dotenv').config({ quiet: true });

const required = [
  'MONGODB_URI',
  'JWT_ACCESS_SECRET',
  'JWT_REFRESH_SECRET',
  'CLOUDINARY_CLOUD_NAME',
  'CLOUDINARY_API_KEY',
  'CLOUDINARY_API_SECRET',
];
const missing = required.filter((key) => !process.env[key]);
if (missing.length) {
  throw new Error(`Missing required environment variables: ${missing.join(', ')}`);
}
if (process.env.JWT_ACCESS_SECRET === process.env.JWT_REFRESH_SECRET) {
  throw new Error('JWT_ACCESS_SECRET and JWT_REFRESH_SECRET must differ');
}

module.exports = {
  nodeEnv: process.env.NODE_ENV || 'development',
  isProduction: process.env.NODE_ENV === 'production',
  port: Number(process.env.PORT) || 5000,
  mongoUri: process.env.MONGODB_URI,
  jwt: {
    accessSecret: process.env.JWT_ACCESS_SECRET,
    refreshSecret: process.env.JWT_REFRESH_SECRET,
    accessTtl: process.env.JWT_ACCESS_TTL || '15m',
    refreshTtlDays: Number(process.env.JWT_REFRESH_TTL_DAYS) || 7,
  },
  tempPasswordTtlHours: Number(process.env.TEMP_PASSWORD_TTL_HOURS) || 72,
  corsOrigins: (process.env.CORS_ORIGINS || '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean),
  setupSecret: process.env.SETUP_SECRET || null,
  cloudinary: {
    cloudName: process.env.CLOUDINARY_CLOUD_NAME,
    apiKey: process.env.CLOUDINARY_API_KEY,
    apiSecret: process.env.CLOUDINARY_API_SECRET,
  },
  signedUrlTtlSeconds: Number(process.env.SIGNED_URL_TTL_SECONDS) || 300,
  // Optional channels: each is disabled when its settings are blank.
  smtp: {
    host: process.env.SMTP_HOST || null,
    port: Number(process.env.SMTP_PORT) || 587,
    secure: process.env.SMTP_SECURE === 'true',
    user: process.env.SMTP_USER || null,
    pass: process.env.SMTP_PASS || null,
    from: process.env.MAIL_FROM || null,
  },
  fcmServiceAccountPath: process.env.FCM_SERVICE_ACCOUNT_PATH || null,
  gemini: {
    apiKey: process.env.GEMINI_API_KEY || null,
    model: process.env.GEMINI_MODEL || 'gemini-2.5-flash',
    timeoutMs: Math.max(3000, Number(process.env.GEMINI_TIMEOUT_MS) || 20000),
    maxOutputTokens: Math.min(2048, Math.max(128, Number(process.env.GEMINI_MAX_OUTPUT_TOKENS) || 700)),
  },
  // Milk bank policies. Values must come from the milk bank's approved protocol.
  policies: {
    // A mother may be screened as a donor only until her youngest child reaches this age.
    donorPostpartumEligibilityMonths: Math.max(1, Number(process.env.DONOR_POSTPARTUM_ELIGIBILITY_MONTHS) || 12),
    // Shelf life of pasteurized milk in months. No default on purpose: when blank,
    // staff enter the period from the approved protocol at final approval.
    pasteurizedShelfLifeMonths: Number(process.env.PASTEURIZED_SHELF_LIFE_MONTHS) > 0 ? Number(process.env.PASTEURIZED_SHELF_LIFE_MONTHS) : null,
    // Released batches expiring within this many days are flagged "near expiration".
    nearExpiryDays: Math.max(1, Number(process.env.MILK_NEAR_EXPIRY_DAYS) || 3),
    // Largest pooled volume one batch may hold (pasteurizer capacity under the
    // approved procedure). No default on purpose: when blank, no limit is applied.
    batchMaxVolumeMl: Number(process.env.BATCH_MAX_VOLUME_ML) > 0 ? Number(process.env.BATCH_MAX_VOLUME_ML) : null,
    // Shelf life of stored raw milk in days, counted from the collection date.
    // When blank, no raw-milk expiration date is set.
    rawShelfLifeDays: Number(process.env.RAW_MILK_SHELF_LIFE_DAYS) > 0 ? Number(process.env.RAW_MILK_SHELF_LIFE_DAYS) : null,
  },
  jobs: {
    enabled: process.env.JOBS_ENABLED !== 'false',
    intervalMinutes: Math.max(1, Number(process.env.JOBS_INTERVAL_MINUTES) || 15),
  },
};
