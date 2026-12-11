const { z, trimmed, objectId, pagination, pastDate } = require('./common');
const { statuses } = require('../config/contracts');

const futureDate = z.coerce
  .date({ message: 'Invalid date' })
  .refine((d) => !Number.isNaN(d.getTime()) && d.getTime() > Date.now() - 5 * 60 * 1000, 'Date must be in the future');

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Use 24-hour HH:MM');

// ---------- Schedules ----------

const createSchedule = z.object({
  donorId: objectId.optional(), // staff only; donors schedule for themselves
  collectionMethod: z.enum(statuses.collectionMethods).default('Pickup'),
  pickupAt: futureDate,
  pickupAddress: z.string().trim().max(300).optional(),
  // Donor pickups: 'profile' or a saved address id; the server snapshots that address.
  addressId: z.string().regex(/^(profile|[0-9a-f]{24})$/, 'Invalid address id').optional(),
  contactNumber: z.string().trim().max(20).optional(),
  outpost: z.string().trim().max(100).optional(),
  estimatedBags: z
    .array(z.object({ volumeMl: z.coerce.number().positive('Volume must be greater than 0').max(5000), label: z.string().trim().max(100).optional() }))
    .max(100)
    .optional(),
  contactPerson: z.string().trim().max(150).optional(),
  notes: z.string().trim().max(2000).optional(),
});

const listSchedules = z.object({
  ...pagination,
  status: z.enum(statuses.scheduleStatuses).optional(),
  collectionMethod: z.enum(statuses.collectionMethods).optional(),
  from: z.coerce.date().optional(),
  to: z.coerce.date().optional(),
  outpost: z.string().max(100).optional(),
  donor: objectId.optional(),
  assignedToMe: z.enum(['true', 'false']).optional(),
  q: z.string().max(60).optional(),
});

const donorLookup = z.object({ q: z.string().max(60).optional(), id: objectId.optional() });
const assign = z.object({ personnelId: objectId });
const reschedule = z.object({ pickupAt: futureDate, reason: trimmed(500) });
const reason = z.object({ reason: trimmed(500) });

// ---------- Donations ----------

const bag = z.object({
  volumeMl: z.coerce.number({ message: 'Enter the measured volume' }).positive('Volume must be greater than 0').max(5000),
  collectionDate: pastDate.optional(),
  childId: objectId.optional(),
  label: z.string().trim().max(200).optional(),
});

const createDonation = z.object({
  donorId: objectId,
  scheduleId: objectId.optional(),
  collectionDate: pastDate,
  collectionTime: time.optional(),
  outpost: z.string().trim().max(100).optional(),
  location: z.string().trim().max(200).optional(),
  bloodSampleStatus: z.enum(['NotRequired', 'Pending', 'Collected', 'Submitted']).default('Pending'),
  notes: z.string().trim().max(2000).optional(),
  bags: z.array(bag).min(1, 'Record at least one bag').max(100),
});

const listDonations = z.object({
  ...pagination,
  donor: objectId.optional(),
  collectionStatus: z.enum(statuses.collectionStatuses).optional(),
  screeningStatus: z.enum(statuses.screeningStatuses).optional(),
  outpost: z.string().max(100).optional(),
  from: z.coerce.date().optional(),
  to: z.coerce.date().optional(),
  q: z.string().max(60).optional(),
});

const receive = z.object({ storageUnitId: objectId, remarks: z.string().trim().max(1000).optional() });

const screening = z.object({
  screeningStatus: z.enum(['Cleared', 'Failed']),
  notes: trimmed(1000),
});

// ---------- Inventory ----------

const listInventory = z.object({
  ...pagination,
  status: z.enum(statuses.inventoryStatuses).optional(),
  facility: z.string().max(100).optional(),
  storageUnit: z.string().max(30).optional(),
  donation: objectId.optional(),
  pendingTransfer: z.enum(['true', 'false']).optional(),
  unitType: z.enum(['Bag', 'Bottle']).optional(),
  batch: objectId.optional(),
  expiringBefore: z.coerce.date().optional(),
  q: z.string().max(60).optional(),
});

// ---------- Batches (Phase 6) ----------

const listBatches = z.object({ ...pagination, status: z.enum(statuses.batchStatuses).optional(), q: z.string().max(60).optional() });

const createBatch = z.object({
  bottles: z
    .array(
      z.object({
        volumeMl: z.coerce.number().positive('Bottle volume must be greater than 0').max(250, 'A bottle holds at most 250 mL'),
        inventoryIds: z.array(objectId).min(1, 'Add at least one bag').max(50),
      })
    )
    .min(1, 'Add at least one bottle')
    .max(46, 'A batch holds at most 46 bottles'),
  notes: z.string().trim().max(2000).optional(),
});

const stepRecord = { date: pastDate.optional(), notes: z.string().trim().max(2000).optional() };
const labStep = z.object({ result: z.enum(['Passed', 'Failed']), ...stepRecord });
const processStep = z.object({ status: z.enum(['Completed', 'Failed']), ...stepRecord });
const coolingStep = processStep.extend({ storageUnitId: objectId.optional() }).refine(
  (v) => v.status !== 'Completed' || v.storageUnitId,
  { message: 'Choose the storage unit for the cooled bottles', path: ['storageUnitId'] }
);
const approval = z
  .object({ decision: z.enum(['Approved', 'Rejected']), notes: z.string().trim().max(2000).optional(), expirationDate: z.coerce.date().optional() })
  .refine((v) => v.decision !== 'Approved' || (v.expirationDate && v.expirationDate.getTime() > Date.now()), {
    message: 'Enter a future expiration date from the official protocol',
    path: ['expirationDate'],
  })
  .refine((v) => v.decision !== 'Rejected' || (v.notes && v.notes.length > 0), { message: 'Give a reason for rejection', path: ['notes'] });

const startTransfer = z.object({
  inventoryIds: z.array(objectId).min(1).max(200),
  toStorageUnitId: objectId.optional(), // omitted only for disposal
  toStatus: z.enum(['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Disposed']),
  remarks: z.string().trim().max(1000).optional(),
});

const transferIds = z.object({ inventoryIds: z.array(objectId).min(1).max(200), remarks: z.string().trim().max(1000).optional() });

// ---------- Storage units ----------

const unitBody = {
  code: z.string().trim().toUpperCase().regex(/^[A-Z0-9-]{2,30}$/, '2-30 letters, numbers or dashes'),
  name: trimmed(100),
  facility: trimmed(100),
  type: z.enum(['Freezer', 'Refrigerator']),
  purpose: z.enum(['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General']).default('General'),
  notes: z.string().trim().max(500).optional(),
};
const createUnit = z.object(unitBody);
const updateUnit = z.object({
  name: unitBody.name.optional(),
  facility: unitBody.facility.optional(),
  type: unitBody.type.optional(),
  purpose: z.enum(['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General']).optional(),
  notes: unitBody.notes,
  active: z.boolean().optional(),
});

module.exports = {
  createSchedule,
  listSchedules,
  donorLookup,
  assign,
  reschedule,
  reason,
  createDonation,
  listDonations,
  receive,
  screening,
  listInventory,
  startTransfer,
  transferIds,
  createUnit,
  updateUnit,
  listBatches,
  createBatch,
  labStep,
  processStep,
  coolingStep,
  approval,
};
