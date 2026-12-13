const { validateAnswers, formatAnswer } = require('../../services/questionnaireService');
const { donorApplication, recipientApplication } = require('../../config/contracts');

function yesAll(section) {
  const out = {};
  for (const q of section.questions) {
    if (q.type === 'yesNo') out[q.id] = false;
    if (q.type === 'text') out[q.id] = 'Because I can help';
    if (q.type === 'select') out[q.id] = q.options[0].value;
    if (q.type === 'multiSelect') out[q.id] = [q.exclusiveOption || q.options[0].value];
  }
  return out;
}

const fullDonorAnswers = () => Object.fromEntries(donorApplication.sections.map((s) => [s.id, yesAll(s)]));

describe('donor questionnaire', () => {
  test('every question has English and Tagalog text', () => {
    for (const s of donorApplication.sections) {
      for (const q of s.questions) {
        expect(q.en).toBeTruthy();
        expect(q.tl).toBeTruthy();
      }
    }
  });

  test('contains all 17 medical history questions', () => {
    expect(donorApplication.sections.find((s) => s.id === 'medicalHistory').questions).toHaveLength(17);
  });

  test('accepts a complete answer set', () => {
    expect(() => validateAnswers(donorApplication, fullDonorAnswers())).not.toThrow();
  });

  test('rejects a missing answer and names the field', () => {
    const answers = fullDonorAnswers();
    delete answers.medicalHistory.smoking;
    try {
      validateAnswers(donorApplication, answers);
      throw new Error('expected failure');
    } catch (err) {
      expect(err.status).toBe(400);
      expect(err.details).toEqual(expect.arrayContaining([expect.objectContaining({ field: 'answers.medicalHistory.smoking' })]));
    }
  });

  test('"None of the above" cannot be combined', () => {
    const answers = fullDonorAnswers();
    answers.medicalHistory.partnerRisk = ['none', 'bisexual'];
    expect(() => validateAnswers(donorApplication, answers)).toThrow();
  });

  test('"Other" requires a specification', () => {
    const answers = fullDonorAnswers();
    answers.interview.howLearned = ['socialMedia', 'other'];
    expect(() => validateAnswers(donorApplication, answers)).toThrow();
    answers.interview.howLearnedOther = 'Radio';
    expect(validateAnswers(donorApplication, answers).interview.howLearnedOther).toBe('Radio');
  });

  test('howLearned takes several answers and saves them as a list', () => {
    const answers = fullDonorAnswers();
    answers.interview.howLearned = ['socialMedia', 'hospital', 'hospital'];
    expect(validateAnswers(donorApplication, answers).interview.howLearned).toEqual(['socialMedia', 'hospital']);
    answers.interview.howLearned = ['radio'];
    expect(() => validateAnswers(donorApplication, answers)).toThrow();
  });

  test('howLearned from an older app (one string) is saved as a one-item list', () => {
    const answers = fullDonorAnswers();
    answers.interview.howLearned = 'barangay';
    expect(validateAnswers(donorApplication, answers).interview.howLearned).toEqual(['barangay']);
  });

  test('stored single-answer howLearned still formats', () => {
    const q = donorApplication.sections[0].questions.find((x) => x.id === 'howLearned');
    expect(formatAnswer(q, 'hospital')).toBe('Hospital / Ospital');
    expect(formatAnswer(q, ['socialMedia', 'other'], 'Radio')).toBe('Social Media; Other / Iba pa: Radio');
  });

  test('drops unknown keys', () => {
    const answers = fullDonorAnswers();
    answers.interview.injected = 'x';
    expect(validateAnswers(donorApplication, answers).interview.injected).toBeUndefined();
  });
});

describe('recipient questionnaire', () => {
  const base = () => ({
    feedingMedical: { feedingMethod: 'formula', motherProducingMilk: false, hospitalAdmitted: false, healthcareRecommended: true },
    request: { reasons: ['premature', 'lowBirthWeight'], whenNeeded: 'asap' },
  });

  test('hospital name is optional and hidden when not admitted', () => {
    const value = validateAnswers(recipientApplication, { ...base(), feedingMedical: { ...base().feedingMedical, hospitalName: 'X' } });
    expect(value.feedingMedical.hospitalName).toBeUndefined();
  });

  test('hospital name is kept when admitted', () => {
    const a = base();
    a.feedingMedical.hospitalAdmitted = true;
    a.feedingMedical.hospitalName = 'Pasig City General Hospital';
    expect(validateAnswers(recipientApplication, a).feedingMedical.hospitalName).toBe('Pasig City General Hospital');
  });

  test('allows multiple reasons', () => {
    expect(validateAnswers(recipientApplication, base()).request.reasons).toEqual(['premature', 'lowBirthWeight']);
  });

  test('formats bilingual answers', () => {
    const q = recipientApplication.sections[0].questions.find((x) => x.id === 'motherProducingMilk');
    expect(formatAnswer(q, true)).toBe('Yes / Oo');
  });
});
