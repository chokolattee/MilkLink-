// Public knowledge for the MilkLink assistant.
//
// Built only from what the public website already shows to a signed-out
// visitor: System Settings text (About, process, eligibility, FAQ, contact)
// and published, Public-audience announcements, events and articles. It is
// read through the same reader filters as the website (contentService with no
// user), so drafts, archived items, audience-restricted content and every
// donor, recipient, patient or staff record are out of reach by construction.
const { SiteSettings } = require('../../models');
const contentService = require('../contentService');
const { publicView } = require('../../utils/siteRules');

const CACHE_MS = 5 * 60 * 1000;
const MAX_ITEM_CHARS = 1200;
const MAX_TOTAL_CHARS = 40000;

// How the platform works, as the public pages describe it. Facts about the
// app's own features only; the milk bank's rules come from System Settings.
const PLATFORM = `MilkLink is the online platform of the Pasig City Human Milk Bank. It connects breastfeeding mothers who can donate milk with infants who need screened donor human milk.
Donor steps on MilkLink: 1) fill in the online donor application and screening questionnaire and sign it electronically (the application opens from "Become a Milk Donor" or "Apply as a donor" on the website); 2) milk bank staff review it and may ask for tests or documents; 3) approved donors receive a MilkLink account; 4) donors bring expressed milk to the milk bank or a collection point as instructed; 5) donors log in to follow their donations.
Recipient family steps on MilkLink: 1) submit the recipient application online ("Request Donor Milk" or "Apply as a recipient"); 2) upload the documents the form asks for; 3) staff review the documents and assess the infant's milk requirement; 4) an approved application becomes a milk request that the milk bank prepares; 5) the family collects the milk and signs for it at hand-over.
Signed-in users can log in on the website or the mobile app to see their application status, donations, milk requests and notifications.`;

let cache = { at: 0, text: '' };

const clip = (s, n = MAX_ITEM_CHARS) => {
  const t = String(s || '').replace(/\s+/g, ' ').trim();
  return t.length > n ? `${t.slice(0, n)}…` : t;
};
const day = (d) => (d ? new Date(d).toISOString().slice(0, 10) : 'not set');

const SECTION_TITLES = {
  about: 'About the milk bank',
  mission: 'Mission',
  vision: 'Vision',
  donationInfo: 'Milk donation information',
  donationProcess: 'Donation process',
  donorEligibility: 'Donor eligibility',
  recipientProcess: 'Recipient application process',
  recipientEligibility: 'Recipient eligibility',
};

async function published(type, query = {}) {
  const pagination = { page: 1, limit: 15, skip: 0 };
  const { items } = await contentService.listVisible(type, null, query, pagination);
  return items;
}

async function build() {
  const site = publicView(await SiteSettings.findOne({ key: 'site' }).lean());
  const [announcements, articles, upcoming, past] = await Promise.all([
    published('announcements'),
    published('articles'),
    published('events'),
    published('events', { when: 'past' }),
  ]);

  const parts = [`## General platform information\n${PLATFORM}`];
  for (const [k, title] of Object.entries(SECTION_TITLES)) {
    if (site.sections[k]) parts.push(`## ${title} (official)\n${clip(site.sections[k], 4000)}`);
  }
  if (site.faqs.length) {
    parts.push(`## FAQ (official)\n${site.faqs.map((f) => `Q: ${clip(f.question, 300)}\nA: ${clip(f.answer, 1500)}`).join('\n')}`);
  }
  const c = site.contact;
  if (Object.keys(c).length) {
    parts.push(`## Contact (official)\n${['address', 'phone', 'email', 'hours'].filter((k) => c[k]).map((k) => `${k}: ${clip(c[k], 300)}`).join('\n')}`);
  }
  const list = (title, items, line) => {
    if (items.length) parts.push(`## ${title}\n${items.map(line).join('\n')}`);
  };
  list('Published announcements', announcements, (a) => `- [${day(a.publicationDate)}] ${clip(a.title, 200)}: ${clip(a.content)}`);
  list('Upcoming events', upcoming, (e) =>
    `- [${day(e.date)}${e.time ? ` ${e.time}${e.endTime ? `-${e.endTime}` : ''}` : ''}] ${clip(e.title, 200)} at ${clip(e.venue, 200)}. Registration ${e.registrationStatus === 'Closed' ? 'closed' : 'open (log in to register)'}. ${clip(e.description)}`);
  list('Past events and milk bank activities', past, (e) => `- [${day(e.date)}] ${clip(e.title, 200)} at ${clip(e.venue, 200)}: ${clip(e.description, 600)}`);
  list('Published articles', articles, (a) => `- [${day(a.publicationDate)}] ${clip(a.title, 200)}: ${clip(a.summary || a.content)}`);

  let text = parts.join('\n\n');
  if (text.length > MAX_TOTAL_CHARS) text = `${text.slice(0, MAX_TOTAL_CHARS)}\n[reference truncated]`;
  return text;
}

/** Public reference text, rebuilt at most every 5 minutes. */
async function getKnowledge() {
  if (cache.text && Date.now() - cache.at < CACHE_MS) return cache.text;
  const text = await build();
  cache = { at: Date.now(), text };
  return text;
}

/** For tests and after large content changes. */
function clearCache() {
  cache = { at: 0, text: '' };
}

module.exports = { getKnowledge, clearCache, build };
