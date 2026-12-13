// Validates questionnaire answers against the shared contract JSON so the
// backend, mobile app and website all use the same question set.
// Answers are recorded as given; this module never decides clinical eligibility.
const ApiError = require('../utils/ApiError');

const isEmpty = (v) => v === undefined || v === null || v === '' || (Array.isArray(v) && v.length === 0);

function isShown(question, answers) {
  if (!question.showIf) return true;
  return answers[question.showIf.questionId] === question.showIf.equals;
}

function validateSection(section, raw) {
  const answers = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw : {};
  const errors = [];
  const value = {};
  const fail = (field, message) => errors.push({ field: `answers.${section.id}.${field}`, message });

  for (const q of section.questions) {
    if (!isShown(q, answers)) continue;
    let v = answers[q.id];
    // A question that changed from select to multiSelect (howLearned) may still
    // get one string from an older app version: read it as a one-item list.
    if (q.type === 'multiSelect' && typeof v === 'string' && v !== '') v = [v];
    if (isEmpty(v)) {
      if (q.required !== false) fail(q.id, q.type === 'multiSelect' ? 'Please select at least one option.' : 'This question is required');
      continue;
    }
    const allowed = (q.options || []).map((o) => o.value);
    let selected = [];

    switch (q.type) {
      case 'yesNo':
        if (typeof v !== 'boolean') fail(q.id, 'Answer Yes or No');
        else value[q.id] = v;
        break;
      case 'text':
        if (typeof v !== 'string' || !v.trim()) fail(q.id, 'Enter an answer');
        else if (v.length > 1000) fail(q.id, 'Answer is too long (max 1000 characters)');
        else value[q.id] = v.trim();
        break;
      case 'select':
        if (!allowed.includes(v)) fail(q.id, 'Choose one of the listed options');
        else {
          value[q.id] = v;
          selected = [v];
        }
        break;
      case 'multiSelect': {
        if (!Array.isArray(v) || v.some((x) => !allowed.includes(x))) {
          fail(q.id, 'Choose from the listed options');
          break;
        }
        const unique = [...new Set(v)];
        if (q.exclusiveOption && unique.includes(q.exclusiveOption) && unique.length > 1) {
          fail(q.id, '"None of the above" cannot be combined with other options');
          break;
        }
        value[q.id] = unique;
        selected = unique;
        break;
      }
      default:
        fail(q.id, 'Unsupported question type');
    }

    if (q.otherOption && selected.includes(q.otherOption)) {
      const other = answers[`${q.id}Other`];
      if (typeof other !== 'string' || !other.trim()) fail(`${q.id}Other`, 'Please specify');
      else value[`${q.id}Other`] = other.trim().slice(0, 500);
    }
  }
  return { value, errors };
}

/** Returns cleaned answers keyed by section id, or throws a 400 listing every problem. */
function validateAnswers(contract, answers) {
  const source = answers && typeof answers === 'object' ? answers : {};
  const value = {};
  const errors = [];
  for (const section of contract.sections) {
    const res = validateSection(section, source[section.id]);
    value[section.id] = res.value;
    errors.push(...res.errors);
  }
  if (errors.length) throw ApiError.badRequest('Please complete the questionnaire', errors);
  return value;
}

/** Human-readable bilingual answer used in PDFs. */
function formatAnswer(question, value, otherValue) {
  if (value === undefined || value === null) return 'Not applicable / Hindi naaangkop';
  const label = (val) => {
    const opt = (question.options || []).find((o) => o.value === val);
    if (!opt) return String(val);
    const text = opt.en === opt.tl ? opt.en : `${opt.en} / ${opt.tl}`;
    return val === question.otherOption && otherValue ? `${text}: ${otherValue}` : text;
  };
  switch (question.type) {
    case 'yesNo':
      return value ? 'Yes / Oo' : 'No / Hindi';
    case 'select':
      return label(value);
    case 'multiSelect':
      // Applications saved before a question became multi-select hold one string.
      return (Array.isArray(value) ? value : [value]).map(label).join('; ');
    default:
      return String(value);
  }
}

module.exports = { validateAnswers, validateSection, formatAnswer };
