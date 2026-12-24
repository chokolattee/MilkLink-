const MB = 1024 * 1024;
const IMAGE = ['image/jpeg', 'image/png', 'image/webp'];
const PDF = ['application/pdf'];

const categories = {
  'donor-lab-document': { folder: 'milklink/donor-applications', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'donor-medical-attachment': { folder: 'milklink/donors', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'recipient-prescription': { folder: 'milklink/recipient-applications', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'recipient-clinical-abstract': { folder: 'milklink/recipient-applications', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'recipient-counseling': { folder: 'milklink/recipient-applications', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'recipient-supporting-document': { folder: 'milklink/recipients', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true },
  'donation-waiver': { folder: 'milklink/donors', mimes: [...IMAGE, ...PDF], maxBytes: 10 * MB, sensitive: true, system: true },
  'profile-image': { folder: 'milklink/profiles', mimes: IMAGE, maxBytes: 3 * MB, sensitive: true },
  signature: { folder: 'milklink/signatures', mimes: ['image/png'], maxBytes: 512 * 1024, sensitive: true, system: true },
  'signed-pdf': { folder: 'milklink/signed-pdfs', mimes: PDF, maxBytes: 20 * MB, sensitive: true, system: true },
  'announcement-cover': { folder: 'milklink/announcements', mimes: IMAGE, maxBytes: 5 * MB, sensitive: false },
  'article-image': { folder: 'milklink/articles', mimes: IMAGE, maxBytes: 5 * MB, sensitive: false },
  'event-cover': { folder: 'milklink/events', mimes: IMAGE, maxBytes: 5 * MB, sensitive: false },
  'educational-material': { folder: 'milklink/educational-materials', mimes: [...IMAGE, ...PDF], maxBytes: 20 * MB, sensitive: false },
};

const MAX_UPLOAD_BYTES = Math.max(...Object.values(categories).map((c) => c.maxBytes));

module.exports = { categories, MAX_UPLOAD_BYTES };
