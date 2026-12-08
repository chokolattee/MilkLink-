// Optional email copies of notifications. Only for users who opted in
// (emailNotifications.enabled) and have an email address. Disabled unless SMTP
// settings are present and the nodemailer package is installed. Never throws.
const env = require('../config/env');

let transport; // undefined = not tried, null = disabled
function transporter() {
  if (transport !== undefined) return transport;
  transport = null;
  const s = env.smtp;
  if (!s.host || !s.from) return null;
  try {
    // eslint-disable-next-line global-require
    const nodemailer = require('nodemailer');
    transport = nodemailer.createTransport({
      host: s.host,
      port: s.port,
      secure: s.secure,
      auth: s.user ? { user: s.user, pass: s.pass } : undefined,
    });
    console.log('Email notifications enabled');
  } catch (err) {
    console.warn('Email notifications disabled:', err.message);
  }
  return transport;
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

const { wantsEmail } = require('../utils/notificationRules');

async function sendNotificationEmail(user, { title, body }) {
  const t = transporter();
  if (!t || !wantsEmail(user)) return false;
  const footer = 'You receive this because you turned on email notifications in MilkLink. You can turn them off in Account settings.';
  try {
    await t.sendMail({
      from: env.smtp.from,
      to: user.email,
      subject: `MilkLink: ${title}`,
      text: `${body}\n\nOpen MilkLink for details.\n\n${footer}`,
      html: `<p>${escapeHtml(body)}</p><p>Open MilkLink for details.</p><hr><p style="font-size:12px;color:#666">${footer}</p>`,
    });
    return true;
  } catch (err) {
    console.warn('Email failed:', err.message);
    return false;
  }
}

module.exports = { sendNotificationEmail, wantsEmail };
