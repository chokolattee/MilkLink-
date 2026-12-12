// MilkLink assistant. One endpoint for the website and the mobile app.
// Public (no sign-in needed) because it only uses public information.
const express = require('express');
const chatbot = require('../services/chatbot/chatbotService');
const { validate } = require('../middleware/validate');
const { chatLimiter } = require('../middleware/rateLimits');
const { chat } = require('../validators/chatValidators');
const { ok } = require('../utils/response');

const router = express.Router();

// Whether the assistant is set up, and suggested questions.
router.get('/', (req, res) => ok(res, chatbot.status()));

// Small body cap on top of the validator's per-field limits.
router.post('/', express.json({ limit: '64kb' }), chatLimiter, validate(chat), async (req, res, next) => {
  try {
    res.set('Cache-Control', 'no-store');
    ok(res, await chatbot.ask(req.valid.body));
  } catch (err) {
    next(err);
  }
});

module.exports = router;
