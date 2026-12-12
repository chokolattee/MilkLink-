const { z } = require('./common');
const { EMAIL_RE } = require('../models/common');

const block = z.string().max(10000);

const siteUpdate = z
  .object({
    sections: z
      .object({
        about: block,
        mission: z.string().max(2000),
        vision: z.string().max(2000),
        donationInfo: block,
        donationProcess: block,
        recipientProcess: block,
        donorEligibility: block,
        recipientEligibility: block,
      })
      .partial()
      .optional(),
    faqs: z
      .array(z.object({ question: z.string().trim().min(1).max(300), answer: z.string().trim().min(1).max(3000) }))
      .max(50)
      .optional(),
    contact: z
      .object({
        address: z.string().trim().max(300),
        phone: z.string().trim().max(60),
        email: z.union([z.literal(''), z.string().trim().toLowerCase().max(254).regex(EMAIL_RE, 'Invalid email address')]),
        hours: z.string().trim().max(200),
      })
      .partial()
      .optional(),
    footerNote: z.string().trim().max(500).optional(),
  })
  .strict();

module.exports = { siteUpdate };
