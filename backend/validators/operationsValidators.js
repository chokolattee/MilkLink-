const { z, trimmed, objectId, pagination, pastDate } = require('./common');
const { statuses } = require('../config/contracts');

const futureDate = z.coerce
  .date({ message: 'Invalid date' })
  .refine((d) => !Number.isNaN(d.getTime()) && d.getTime() > Date.now() - 5 * 60 * 1000, 'Date must be in the future');

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Use 24-hour HH:MM');

// ---------- Schedules ----------

const createSchedule = z.object({
  donorId: objectId.optional(), // staff only; donors schedule for themselves
  childId: objectId.optional(), // one of the donor's registered children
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
const personnelLookup = z.object({ q: z.string().trim().max(60).optional() });
// Either an existing account (personnelId) or a collector without an account (manual), never both.
const assign = z
  .object({
    personnelId: z.string().refine((v) => /^[a-f\d]{24}$/i.test(v), 'Choose a staff account from the list').optional(),
    manual: z
      .object({
        fullName: z
          .string({ message: "Enter the personnel's full name" })
          .trim()
          .min(2, "Enter the personnel's full name (at least 2 characters)")
          .max(150, 'Full name must be 150 characters or fewer'),
        contactNumber: z
          .string()
          .trim()
          .max(20, 'Contact number must be 20 characters or fewer')
          .regex(/^[0-9+()\-\s]*$/, 'Contact number may contain only digits, spaces, +, ( ) and -')
          .optional(),
      })
      .optional(),
  })
  .refine((v) => Boolean(v.personnelId) !== Boolean(v.manual), {
    message: 'Choose a staff account or enter personnel without an account, not both',
    path: ['personnelId'],
  });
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
// Every lab step lists the tests actually run. The overall result must agree with
// them: Passed only when every test passed, Failed only when at least one failed.
const labTest = z.object({
  name: z.string().trim().min(1, 'Enter the test name').max(120),
  result: z.enum(['Passed', 'Failed'], { message: 'Choose Passed or Failed for each test' }),
  reference: z.string().trim().max(120).optional(),
  testedAt: pastDate.optional(),
});
const labStep = z
  .object({ result: z.enum(['Passed', 'Failed']), tests: z.array(labTest).min(1, 'Record at least one laboratory test').max(20), ...stepRecord })
  .refine((v) => v.result !== 'Passed' || v.tests.every((t) => t.result === 'Passed'), {
    message: 'The batch can pass only when every test passed',
    path: ['result'],
  })
  .refine((v) => v.result !== 'Failed' || v.tests.some((t) => t.result === 'Failed'), {
    message: 'Mark the failed test before failing the batch',
    path: ['result'],
  });
const processStep = z.object({ status: z.enum(['Completed', 'Failed']), ...stepRecord });
const pasteurizationStep = processStep
  .extend({
    machine: z.string().trim().max(120).optional(),
    startedAt: pastDate.optional(),
    completedAt: pastDate.optional(),
    temperatureC: z.coerce.number().min(0).max(120).optional(),
    holdMinutes: z.coerce.number().min(0).max(600).optional(),
  })
  .refine((v) => v.status !== 'Completed' || (v.machine && v.machine.length > 0), { message: 'Enter the pasteurizer used', path: ['machine'] })
  .refine((v) => v.status !== 'Completed' || v.temperatureC != null, { message: 'Enter the recorded temperature', path: ['temperatureC'] })
  .refine((v) => v.status !== 'Completed' || v.holdMinutes != null, { message: 'Enter the recorded holding time', path: ['holdMinutes'] })
  .refine((v) => !v.startedAt || !v.completedAt || v.completedAt >= v.startedAt, { message: 'Completion cannot be before the start', path: ['completedAt'] });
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

const listStoredCollections = z.object({
  storageUnit: z.string().max(30).optional(),
  q: z.string().max(60).optional(),
});


// ---------- Storage units ----------

const unitBody = {
  code: z.string().trim().toUpperCase().regex(/^[A-Z0-9-]{2,30}$/, '2-30 letters, numbers or dashes'),
  name: trimmed(100),
  facility: trimmed(100),
  // No `type` (Freezer/Refrigerator): the form does not ask for it. The model
  // keeps the field with a default so existing records stay valid.
  purpose: z.enum(['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General']).default('General'),
  storageType: z.enum(['Unpasteurized', 'Pasteurized'], { message: 'Choose Unpasteurized or Pasteurized' }),
  location: z.string().trim().max(150).optional(),
  capacityMl: z.coerce.number({ message: 'Enter the maximum capacity in mL' }).int('Use whole mL').positive('Capacity must be greater than 0').max(10000000),
  notes: z.string().trim().max(500).optional(),
  // Occupied and remaining capacity are computed from inventory; they are never accepted.
};
// The fridge form asks only for name, capacity limit and active state. Code and
// facility are filled in by the server; the storage type is set internally
// (Unpasteurized, so the fridge can take collected milk) and never changes.
// Any other key sent by an old client is stripped by zod.
const createUnit = z.object({
  name: unitBody.name,
  capacityMl: unitBody.capacityMl,
  active: z.boolean().default(true),
});
// Edit accepts the same three form fields. Code, facility, storage type and
// purpose are never changed by an edit, so stored inventory keeps pointing at
// the same fridge. Unknown keys are stripped by zod.
const updateUnit = z.object({
  name: unitBody.name.optional(),
  capacityMl: unitBody.capacityMl.optional(),
  active: z.boolean().optional(),
});

module.exports = {
  createSchedule,
  listSchedules,
  donorLookup,
  assign,
  personnelLookup,
  reschedule,
  reason,
  createDonation,
  listDonations,
  receive,
  screening,
  listInventory,
  listStoredCollections,
  createUnit,
  updateUnit,
  listBatches,
  createBatch,
  labStep,
  processStep,
  pasteurizationStep,
  coolingStep,
  approval,
};
