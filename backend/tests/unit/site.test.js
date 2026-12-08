const { publicView } = require('../../utils/siteRules');
const { siteUpdate } = require('../../validators/siteValidators');

describe('public site view', () => {
  test('empty settings publish nothing', () => {
    expect(publicView(null)).toEqual({ sections: {}, faqs: [], contact: {}, footerNote: '', updatedAt: null });
  });
  test('only filled sections and contact fields are published', () => {
    const v = publicView({
      sections: { about: 'About text', donationInfo: '   ', donorEligibility: '' },
      contact: { phone: '123', email: '' },
      faqs: [{ question: 'Q', answer: 'A' }],
    });
    expect(v.sections).toEqual({ about: 'About text' });
    expect(v.contact).toEqual({ phone: '123' });
    expect(v.faqs).toEqual([{ question: 'Q', answer: 'A' }]);
  });
});

describe('site settings validation', () => {
  test('accepts partial updates', () => {
    expect(siteUpdate.safeParse({ sections: { about: 'x' } }).success).toBe(true);
    expect(siteUpdate.safeParse({ contact: { email: '' } }).success).toBe(true);
  });
  test('rejects unknown fields, bad email and oversize FAQ lists', () => {
    expect(siteUpdate.safeParse({ updatedBy: 'x' }).success).toBe(false);
    expect(siteUpdate.safeParse({ sections: { hero: 'x' } }).success).toBe(true); // unknown section keys are stripped
    expect(siteUpdate.safeParse({ contact: { email: 'nope' } }).success).toBe(false);
    const faqs = Array.from({ length: 51 }, () => ({ question: 'q', answer: 'a' }));
    expect(siteUpdate.safeParse({ faqs }).success).toBe(false);
  });
});
