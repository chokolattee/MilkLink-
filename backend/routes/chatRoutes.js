// MilkLink assistant. One endpoint for the website and the mobile app.
// Public (no sign-in needed) because it only uses public information.
const express = require('express');
const chatbot = require('../services/chatbot/chatbotService');
const { validate } = require('../middleware/validate');
const { chatLimiter } = require('../middleware/rateLimits');
const { chat } = require('../validators/chatValidators');
const { ok } = require('../utils/response');
const { optionalAuth } = require('../middleware/auth');
const { isStaffAccount } = require('../utils/permissions');
const ApiError = require('../utils/ApiError');

const router = express.Router();

// The assistant serves visitors, donors and recipients only. A signed-in
// Staff, Admin or SuperAdmin account is refused (the apps also hide it).
const noStaff = (req, res, next) => (isStaffAccount(req.user) ? next(ApiError.forbidden('The assistant is not available for staff accounts')) : next());

// Whether the assistant is set up, and suggested questions.
router.get('/', optionalAuth, noStaff, (req, res) => ok(res, chatbot.status()));

// Small body cap on top of the validator's per-field limits.
router.post('/', express.json({ limit: '64kb' }), optionalAuth, noStaff, chatLimiter, validate(chat), async (req, res, next) => {
  try {
    res.set('Cache-Control', 'no-store');
    ok(res, await chatbot.ask(req.valid.body));
  } catch (err) {
    next(err);
  }
});

module.exports = router;
