const { z } = require('./common');

// Limits keep each Gemini call small and bounded.
const MAX_MESSAGE = 1000;
const MAX_TURNS = 12;

const turn = z.object({
  role: z.enum(['user', 'model']),
  text: z.string().trim().min(1).max(2000),
});

const chat = z.object({
  message: z.string().trim().min(1, 'Type a question').max(MAX_MESSAGE, `Use at most ${MAX_MESSAGE} characters`),
  // Earlier turns of this session, oldest first. The server keeps nothing.
  history: z.array(turn).max(MAX_TURNS * 2).default([]),
  language: z.enum(['auto', 'en', 'tl']).default('auto'),
});

module.exports = { chat, MAX_MESSAGE, MAX_TURNS };
