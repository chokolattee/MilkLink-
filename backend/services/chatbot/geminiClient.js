// Minimal Google Gemini REST client (generateContent), using Node's built-in
// fetch: no SDK dependency. The API key is sent in a header, never in the URL,
// and never leaves the server.
const env = require('../../config/env');
const ApiError = require('../../utils/ApiError');

const BASE = 'https://generativelanguage.googleapis.com/v1beta/models';

const unavailable = (message = 'The MilkLink assistant is not available right now. Please try again later.') =>
  new ApiError(503, 'ASSISTANT_UNAVAILABLE', message);

const isConfigured = () => Boolean(env.gemini.apiKey);

/**
 * Sends one conversation and returns the reply text.
 * contents: [{ role: 'user' | 'model', parts: [{ text }] }]
 */
async function generate({ systemInstruction, contents }) {
  if (!isConfigured()) throw unavailable('The MilkLink assistant has not been set up yet.');
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), env.gemini.timeoutMs);
  let res;
  try {
    res = await fetch(`${BASE}/${encodeURIComponent(env.gemini.model)}:generateContent`, {
      method: 'POST',
      signal: controller.signal,
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': env.gemini.apiKey },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: systemInstruction }] },
        contents,
        generationConfig: { temperature: 0.35, topP: 0.9, maxOutputTokens: env.gemini.maxOutputTokens },
        safetySettings: [
          'HARM_CATEGORY_HARASSMENT',
          'HARM_CATEGORY_HATE_SPEECH',
          'HARM_CATEGORY_SEXUALLY_EXPLICIT',
          'HARM_CATEGORY_DANGEROUS_CONTENT',
        ].map((category) => ({ category, threshold: 'BLOCK_MEDIUM_AND_ABOVE' })),
      }),
    });
  } catch (err) {
    throw unavailable(err.name === 'AbortError' ? 'The assistant took too long to answer. Please try again.' : undefined);
  } finally {
    clearTimeout(timer);
  }

  if (!res.ok) {
    // Provider details (which may echo request data) are logged, not returned.
    const detail = await res.text().catch(() => '');
    console.error(`[gemini] HTTP ${res.status}: ${detail.slice(0, 500)}`);
    if (res.status === 429) throw new ApiError(429, 'RATE_LIMITED', 'The assistant is busy. Please try again in a minute.');
    throw unavailable();
  }

  const data = await res.json().catch(() => ({}));
  if (data.promptFeedback?.blockReason) return null;
  const candidate = data.candidates?.[0];
  if (!candidate || candidate.finishReason === 'SAFETY') return null;
  const text = (candidate.content?.parts || []).map((p) => p.text || '').join('').trim();
  return text || null;
}

module.exports = { generate, isConfigured };
