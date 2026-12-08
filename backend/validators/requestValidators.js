const { z, objectId, pagination } = require('./common');
const { statuses } = require('../config/contracts');

const optText = (max) => z.string().trim().max(max).optional();

const base = {
  requestType: z.enum(statuses.requestTypes),
  facility: optText(150),
  ward: optText(100),
  requestedQuantityMl: z.coerce.number().positive('Quantity must be greater than 0').max(100000),
  willingToWait: z.boolean().default(false),
  weightKg: z.coerce.number().min(0.2).max(30).optional(),
  diagnosis: optText(1000),
};

const inpatientNeedsWard = (v) => v.requestType !== 'Inpatient' || (v.facility && v.ward);
const wardMsg = { message: 'Inpatient requests need the facility and ward', path: ['ward'] };

const createRequest = z
  .object({ ...base, recipientId: objectId.optional(), notes: optText(1000) })
  .refine(inpatientNeedsWard, wardMsg);

const updateRequest = z.object({
  requestType: base.requestType.optional(),
  facility: base.facility,
  ward: base.ward,
  requestedQuantityMl: base.requestedQuantityMl.optional(),
  willingToWait: z.boolean().optional(),
  weightKg: base.weightKg,
  diagnosis: base.diagnosis,
});

const listRequests = z.object({
  ...pagination,
  status: z.enum(statuses.requestStatuses).optional(),
  requestType: z.enum(statuses.requestTypes).optional(),
  recipient: objectId.optional(),
  courierMe: z.enum(['true', 'false']).optional(),
  q: z.string().max(60).optional(),
  facility: z.string().max(150).optional(),
  from: z.coerce.date().optional(),
  to: z.coerce.date().optional(),
});

const review = z
  .object({
    action: z.enum(['startReview', 'correction', 'reject', 'approve']),
    reason: optText(2000),
    approvedQuantityMl: z.coerce.number().positive().max(100000).optional(),
  })
  .refine((v) => !['correction', 'reject'].includes(v.action) || (v.reason && v.reason.length > 0), { message: 'A reason is required', path: ['reason'] });

const allocate = z.object({
  items: z.array(z.object({ inventoryId: objectId, quantityMl: z.coerce.number().positive() })).min(1).max(100),
});

const reason = z.object({ reason: z.string().trim().min(1, 'A reason is required').max(1000) });

const dispense = z
  .object({
    method: z.enum(['Pickup', 'Delivery']),
    receivingPerson: optText(150),
    address: optText(300),
    courierId: objectId.optional(),
    remarks: optText(1000),
  })
  .refine((v) => v.method !== 'Delivery' || (v.address && v.address.length > 0), { message: 'Enter the delivery address', path: ['address'] });

const complete = z.object({ receivingPerson: optText(150), acknowledgedBy: optText(150), remarks: optText(1000) });

const documentKind = z.object({ kind: z.enum(['prescription', 'clinicalAbstract', 'others']) });

module.exports = { createRequest, updateRequest, listRequests, review, allocate, reason, dispense, complete, documentKind };
