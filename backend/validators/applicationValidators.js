const { z, trimmed, phone, optionalEmail, pastDate, pagination, objectId } = require('./common');
const { statuses } = require('../config/contracts');
const requestRules = require('../utils/requestRules');

const name = trimmed(80);

// Pasig barangay-to-district list shared with the Flutter forms.
const pasigDistricts = require('../../shared/contracts/pasig-barangays.json').districts;
const districtOfBarangay = (b) => Object.keys(pasigDistricts).find((d) => pasigDistricts[d].includes(b));

/**
 * Shared address rule for donor and recipient applications.
 * Pasig residents: district + barangay must match the official list (district is
 * derived from the barangay when an older client omits it). Others: free-text city + barangay.
 */
function checkAddress(a, inPasig, ctx) {
  if (inPasig) {
    if (!a.barangay) return ctx.addIssue({ code: 'custom', path: ['barangay'], message: 'Barangay is required' });
    const actual = districtOfBarangay(a.barangay);
    if (!actual) return ctx.addIssue({ code: 'custom', path: ['barangay'], message: 'Select a Pasig City barangay' });
    if (a.district && a.district !== actual) {
      ctx.addIssue({ code: 'custom', path: ['barangay'], message: `Barangay does not belong to ${a.district}` });
    }
  } else {
    if (!a.barangay) ctx.addIssue({ code: 'custom', path: ['barangay'], message: 'Barangay is required' });
    if (!a.city) ctx.addIssue({ code: 'custom', path: ['city'], message: 'City is required when residing outside Pasig City' });
  }
}
const addressFields = {
  houseNumber: z.string().trim().max(100).optional().default(''),
  street: trimmed(200),
  district: z.string().trim().max(20).optional().default(''),
  barangay: z.string().trim().max(100).optional().default(''),
  city: z.string().trim().max(100).optional().default(''),
};
const normalizeAddress = (a, inPasig) =>
  inPasig ? { ...a, district: districtOfBarangay(a.barangay) || a.district, city: 'Pasig City' } : { ...a, district: '' };
// Submissions store "no email" explicitly as null.
const appEmail = optionalEmail.transform((v) => v ?? null);

const child = z.object({
  name: trimmed(150),
  dateOfBirth: pastDate,
  sex: z.enum(['Male', 'Female']),
  birthWeightKg: z.coerce.number({ message: 'Enter a number' }).min(0.2, 'Too low').max(8, 'Too high'),
  gestationWeeks: z.coerce.number({ message: 'Enter a number' }).int().min(20, 'Too low').max(45, 'Too high'),
});

const printedName = trimmed(150, 3).refine((v) => v.split(/\s+/).length >= 2, 'Enter your complete legal name');

const consent = z.object({
  informationAccuracy: z.literal(true, { message: 'Required' }),
  dataPrivacy: z.literal(true, { message: 'Required' }),
  acknowledgment: z.literal(true, { message: 'Required' }),
  termsAccepted: z.literal(true, { message: 'You must accept the Terms and Conditions' }),
  printedName,
});

const answersRecord = z.record(z.string(), z.any());

const donorApplication = z.object({
  language: z.enum(['en', 'tl']).default('en'),
  personal: z.object({
    firstName: name,
    middleName: z.string().trim().max(80).optional().default(''),
    lastName: name,
    email: appEmail,
    dateOfBirth: pastDate.refine((d) => {
      const years = (Date.now() - d.getTime()) / (365.25 * 24 * 3600 * 1000);
      return years >= 12 && years <= 65;
    }, 'Check the date of birth'),
    contactNumber: phone,
  }),
  address: z
    .object({ outsidePasig: z.boolean(), ...addressFields })
    .superRefine((a, ctx) => checkAddress(a, !a.outsidePasig, ctx))
    .transform((a) => normalizeAddress(a, !a.outsidePasig)),
  children: z.array(child).min(1, 'Add at least one child').max(10),
  donorType: z.enum(statuses.donorTypes),
  answers: z.object({ interview: answersRecord, medicalHistory: answersRecord, childHealth: answersRecord }),
  consent,
});

const recipientApplication = z.object({
  language: z.enum(['en', 'tl']).default('en'),
  guardian: z
    .object({
      firstName: name,
      middleName: name,
      lastName: name,
      relationship: trimmed(60),
      contactNumber: phone,
      email: appEmail,
      residesInPasig: z.boolean(),
      ...addressFields,
      province: z.string().trim().max(100).optional().default(''),
    })
    .superRefine((g, ctx) => checkAddress(g, g.residesInPasig, ctx))
    .transform((g) => (g.residesInPasig ? { ...normalizeAddress(g, true), province: '' } : normalizeAddress(g, false))),
  child,
  answers: z.object({ feedingMedical: answersRecord, request: answersRecord }),
  consent,
});

// Milk requirement entered from the submitted documents when a recipient
// application is approved. Limits match the milk request (5000 mL a day, 90 days).
const milkAssessment = z
  .object({
    volume: z.coerce.number().positive('Enter the required milk volume').max(100000),
    volumeUnit: z.enum(['mL', 'L']),
    frequency: z.enum(['PerDay', 'PerFeeding', 'Other']),
    frequencyOther: z.string().trim().max(200).optional(),
    feedingsPerDay: z.coerce.number().int().min(1).max(24).optional(),
    dailyVolumeMl: z.coerce.number().positive().max(5000).optional(),
    durationDays: z.coerce.number().int('Use whole days').min(1, 'At least 1 day').max(90),
    notes: z.string().trim().max(2000).optional(),
  })
  .superRefine((a, ctx) => {
    if (a.frequency === 'PerFeeding' && !a.feedingsPerDay) {
      ctx.addIssue({ code: 'custom', path: ['feedingsPerDay'], message: 'Enter the number of feedings per day' });
    }
    if (a.frequency === 'Other') {
      if (!a.frequencyOther) ctx.addIssue({ code: 'custom', path: ['frequencyOther'], message: 'Specify the frequency' });
      if (!a.dailyVolumeMl) ctx.addIssue({ code: 'custom', path: ['dailyVolumeMl'], message: 'Enter the equivalent volume per day' });
    }
    const daily = requestRules.assessmentTotals(a).dailyVolumeMl;
    if (daily != null && daily > 5000) ctx.addIssue({ code: 'custom', path: ['volume'], message: 'The daily requirement cannot be more than 5000 mL' });
  });

const review = z.object({
  status: z.enum(['UnderReview', 'ForCorrection', 'Approved', 'Rejected']),
  note: z.string().trim().max(2000).optional(),
  // Required by the recipient service when status is Approved; ignored for donors.
  milkAssessment: milkAssessment.optional(),
});

// Laboratory results are encoded manually by staff; no OCR extraction.
const screeningResult = z.object({
  test: trimmed(150),
  result: z.enum(statuses.labResults),
  date: pastDate,
  notes: z.string().trim().max(1000).optional(),
  laboratory: z.string().trim().max(150).optional(),
  labReference: z.string().trim().max(100).optional(),
  // A laboratory document uploaded through POST /:id/screening/document.
  documentId: objectId.optional(),
});

const screeningParams = z.object({ id: objectId, resultId: objectId });

// Staff correction of an encoded result. A reason is required for the record.
const screeningCorrection = z
  .object({
    test: trimmed(150).optional(),
    result: z.enum(statuses.labResults).optional(),
    date: pastDate.optional(),
    notes: z.string().trim().max(1000).optional(),
    laboratory: z.string().trim().max(150).optional(),
    labReference: z.string().trim().max(100).optional(),
    documentId: objectId.optional(),
    reason: z.string().trim().min(1, 'Give the reason for the correction').max(500),
  })
  .refine((v) => ['test', 'result', 'date', 'notes', 'laboratory', 'labReference', 'documentId'].some((k) => v[k] !== undefined), {
    message: 'Change at least one field',
  });

const listApplications = z.object({
  ...pagination,
  status: z.enum(statuses.applicationStatuses).optional(),
  pdfStatus: z.enum(['Pending', 'Generating', 'Generated', 'Failed']).optional(),
  q: z.string().max(100).optional(),
});

const listDonors = z.object({
  ...pagination,
  q: z.string().max(100).optional(),
  eligibilityStatus: z.enum(statuses.eligibilityStatuses).optional(),
  verificationStatus: z.enum(statuses.verificationStatuses).optional(),
  donorType: z.enum(statuses.donorTypes).optional(),
  hasAccount: z.enum(['true', 'false']).optional(),
  includeArchived: z.enum(['true', 'false']).optional(),
});

const listRecipients = z.object({
  ...pagination,
  q: z.string().max(100).optional(),
  status: z.enum(statuses.recipientStatuses).optional(),
  latestRequestStatus: z.enum(statuses.requestStatuses).optional(),
  hasAccount: z.enum(['true', 'false']).optional(),
  includeArchived: z.enum(['true', 'false']).optional(),
});

const addressUpdate = z
  .object({ outsidePasig: z.boolean(), ...addressFields })
  .superRefine((a, ctx) => checkAddress(a, !a.outsidePasig, ctx))
  .transform((a) => normalizeAddress(a, !a.outsidePasig));

// Account profile address (Edit Profile). Same rules as the application
// address; province is kept only for addresses outside Pasig City.
const profileAddress = z
  .object({ outsidePasig: z.boolean(), ...addressFields, province: z.string().trim().max(100).optional().default('') })
  .superRefine((a, ctx) => checkAddress(a, !a.outsidePasig, ctx))
  .transform((a) => ({ ...normalizeAddress(a, !a.outsidePasig), province: a.outsidePasig ? a.province : '' }));

const donorSelfUpdate = z.object({
  contactNumber: phone.optional(),
  email: optionalEmail,
  address: addressUpdate.optional(),
});

const donorStaffUpdate = donorSelfUpdate.extend({ donorType: z.enum(statuses.donorTypes).optional() });

// Donor screening decision. Remarks are required for deferral and disqualification.
const eligibility = z
  .object({
    eligibilityStatus: z.enum(statuses.eligibilityStatuses),
    notes: z.string().trim().max(2000).optional(),
  })
  .refine((v) => !statuses.eligibilityRemarksRequired.includes(v.eligibilityStatus) || (v.notes && v.notes.length > 0), {
    message: 'Enter the remarks or reason for this decision',
    path: ['notes'],
  });

const requirementParams = z.object({ id: objectId, type: z.enum(statuses.recipientRequirementDocuments) });
const requirementDecision = z.object({
  status: z.enum(['Verified', 'Rejected']),
  remarks: z.string().trim().max(1000).optional(),
});

const recipientSelfUpdate = z.object({
  contactNumber: phone.optional(),
  email: optionalEmail,
  street: z.string().trim().min(1).max(200).optional(),
  barangay: z.string().trim().max(100).optional(),
  city: z.string().trim().max(100).optional(),
  province: z.string().trim().max(100).optional(),
});

const assessment = z
  .object({
    assessedQuantityMl: z.coerce.number().min(0).max(100000),
    periodStart: z.coerce.date(),
    periodEnd: z.coerce.date(),
    notes: z.string().trim().max(2000).optional(),
  })
  .refine((a) => a.periodEnd >= a.periodStart, { path: ['periodEnd'], message: 'End must be after start' });

const idParam = z.object({ id: objectId });

module.exports = {
  donorApplication,
  recipientApplication,
  child,
  review,
  milkAssessment,
  screeningResult,
  screeningParams,
  screeningCorrection,
  listApplications,
  listDonors,
  listRecipients,
  donorSelfUpdate,
  profileAddress,
  donorStaffUpdate,
  eligibility,
  requirementParams,
  requirementDecision,
  recipientSelfUpdate,
  assessment,
  idParam,
};
