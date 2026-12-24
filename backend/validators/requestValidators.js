const { z, objectId, pagination } = require('./common');
const { statuses } = require('../config/contracts');

const optText = (max) => z.string().trim().max(max).optional();

const inpatientNeedsWard = (v) => v.requestType !== 'Inpatient' || (v.facility && v.ward);
const wardMsg = { message: 'Inpatient requests need the facility and ward', path: ['ward'] };

// Total requested volume = daily volume x number of days; the server computes it.
const createRequest = z
  .object({
    requestType: z.enum(statuses.requestTypes),
    facility: optText(150),
    ward: optText(100),
    dailyVolumeMl: z.coerce.number().positive('Daily volume must be greater than 0').max(5000),
    durationDays: z.coerce.number().int('Use whole days').min(1, 'At least 1 day').max(90),
    weightKg: z.coerce.number().min(0.2).max(30).optional(),
    diagnosis: optText(1000),
    recipientId: objectId.optional(),
    notes: optText(1000),
  })
  .refine(inpatientNeedsWard, wardMsg);

const listRequests = z.object({
  ...pagination,
  status: z.enum(statuses.requestStatuses).optional(),
  requestType: z.enum(statuses.requestTypes).optional(),
  recipient: objectId.optional(),
  q: z.string().max(60).optional(),
  facility: z.string().max(150).optional(),
  from: z.coerce.date().optional(),
  to: z.coerce.date().optional(),
});

const reserve = z.object({
  // Volume to reserve from each approved (Stage D) batch.
  allocations: z
    .array(z.object({ batchId: objectId, quantityMl: z.coerce.number().positive('Enter a volume greater than 0').max(1000000) }))
    .min(1, 'Choose at least one approved batch')
    .max(100),
  remarks: optText(1000),
});

const reason = z.object({ reason: z.string().trim().min(1, 'A reason is required').max(1000) });

const dispense = z.object({
  dispensedQuantityMl: z.coerce.number().positive('Enter the quantity released').max(100000),
  method: z.enum(['Pickup', 'Delivery'], { message: 'Choose how the milk is released' }),
  releasedAt: z.coerce.date().optional(),
  remarks: optText(1000),
});

// Multipart form (the signature PNG comes as the "signature" file), so numbers arrive as text.
const handover = z.object({
  receivedByName: z.string().trim().min(2, 'Enter the full name of the person receiving the milk').max(150),
  relationship: optText(100),
  quantityReceivedMl: z.coerce.number().positive('Enter the quantity received').max(100000),
  handedOverAt: z.coerce.date().optional(),
  remarks: optText(1000),
});

const documentKind = z.object({ kind: z.enum(['prescription', 'clinicalAbstract', 'others']) });

module.exports = { createRequest, listRequests, reserve, reason, dispense, handover, documentKind };
