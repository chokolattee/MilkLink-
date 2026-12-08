// Pure helpers for public site settings (no env or database imports).

/** Only filled-in content is published, so empty sections stay hidden on the website. */
function publicView(doc) {
  const s = (doc && doc.sections) || {};
  const sections = {};
  for (const [k, v] of Object.entries(s)) if (typeof v === 'string' && v.trim()) sections[k] = v;
  const c = (doc && doc.contact) || {};
  const contact = {};
  for (const k of ['address', 'phone', 'email', 'hours']) if (c[k] && String(c[k]).trim()) contact[k] = c[k];
  return {
    sections,
    faqs: ((doc && doc.faqs) || []).filter((f) => f.question && f.answer).map(({ question, answer }) => ({ question, answer })),
    contact,
    footerNote: (doc && doc.footerNote) || '',
    updatedAt: (doc && doc.updatedAt) || null,
  };
}

module.exports = { publicView };
