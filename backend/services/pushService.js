// Optional Firebase Cloud Messaging push. Disabled unless FCM_SERVICE_ACCOUNT_PATH
// is set and the firebase-admin package is installed. Never throws to callers.
const fs = require('fs');
const env = require('../config/env');
const { DeviceToken } = require('../models');

let messaging; // undefined = not tried yet, null = disabled
function client() {
  if (messaging !== undefined) return messaging;
  messaging = null;
  if (!env.fcmServiceAccountPath) return null;
  try {
    // eslint-disable-next-line global-require
    const admin = require('firebase-admin');
    const credentials = JSON.parse(fs.readFileSync(env.fcmServiceAccountPath, 'utf8'));
    const app = admin.apps.length ? admin.app() : admin.initializeApp({ credential: admin.credential.cert(credentials) });
    messaging = app.messaging();
    console.log('Push notifications enabled');
  } catch (err) {
    console.warn('Push notifications disabled:', err.message);
  }
  return messaging;
}

const INVALID = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token', 'messaging/invalid-argument']);

/** Sends a push to every registered device of the given users. Title and body must not contain medical details. */
async function sendToUsers(userIds, { title, body, data = {} }) {
  const m = client();
  if (!m || !userIds.length) return { sent: 0 };
  const tokens = await DeviceToken.find({ user: { $in: userIds } }).select('token');
  if (!tokens.length) return { sent: 0 };
  const strData = Object.fromEntries(Object.entries(data).filter(([, v]) => v != null).map(([k, v]) => [k, String(v)]));
  let sent = 0;
  for (let i = 0; i < tokens.length; i += 500) {
    const chunk = tokens.slice(i, i + 500);
    try {
      const res = await m.sendEachForMulticast({ tokens: chunk.map((t) => t.token), notification: { title, body }, data: strData });
      sent += res.successCount;
      const dead = res.responses.map((r, idx) => (!r.success && r.error && INVALID.has(r.error.code) ? chunk[idx].token : null)).filter(Boolean);
      if (dead.length) await DeviceToken.deleteMany({ token: { $in: dead } });
    } catch (err) {
      console.warn('Push failed:', err.message);
    }
  }
  return { sent };
}

async function registerDevice(userId, { token, platform }) {
  await DeviceToken.findOneAndUpdate({ token }, { $set: { user: userId, platform, lastSeenAt: new Date() } }, { upsert: true });
  return { registered: true };
}

async function unregisterDevice(userId, token) {
  await DeviceToken.deleteOne({ token, user: userId });
  return { unregistered: true };
}

module.exports = { sendToUsers, registerDevice, unregisterDevice, enabled: () => Boolean(client()) };
