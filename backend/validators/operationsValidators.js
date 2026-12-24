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
  // Donor's estimate of the total volume only. Bag quantities, codes or
  // allocations are never accepted (zod strips unknown keys).
  estimatedVolume: z.coerce.number().positive('Volume must be greater than 0').max(100000).optional(),
  estimatedVolumeUnit: z.enum(statuses.volumeUnits).default('mL'),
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

// The total donated volume and its unit, and the Unpasteurized fridge the raw
// milk is stored in. Per-bag volumes are not accepted (zod strips unknown keys).
const createDonation = z.object({
  donorId: objectId,
  scheduleId: objectId.optional(),
  collectionDate: pastDate,
  collectionTime: time.optional(),
  outpost: z.string().trim().max(100).optional(),
  location: z.string().trim().max(200).optional(),
  bloodSampleStatus: z.enum(['NotRequired', 'Pending', 'Collected', 'Submitted']).default('Pending'),
  notes: z.string().trim().max(2000).optional(),
  totalVolume: z.coerce.number({ message: 'Enter the total donated volume' }).positive('Volume must be greater than 0').max(100000),
  volumeUnit: z.enum(statuses.volumeUnits, { message: 'Choose mL or L' }),
  storageUnitId: objectId,
});

// Staff correction of the actual collected volume before processing starts.
const correctVolume = z.object({
  totalVolume: z.coerce.number({ message: 'Enter the actual collected volume' }).positive('Volume must be greater than 0').max(100000),
  volumeUnit: z.enum(statuses.volumeUnits, { message: 'Choose mL or L' }),
  reason: trimmed(500),
});

const listDonations = z.object({
  ...pagination,
  donor: objectId.optional(),
  donationStage: z.enum(statuses.donationStages).optional(),
  milkStage: z.enum(statuses.milkStages).optional(),
  outpost: z.string().max(100).optional(),
  from: z.coerce.date().optional(),
  to: z.coerce.date().optional(),
  q: z.string().max(60).optional(),
});

// ---------- Inventory ----------

// Donation inventory: search by donation reference, donor reference or batch
// reference (q), filter by stage, donor, batch and assignment.
const listInventory = z.object({
  ...pagination,
  stage: z.enum(statuses.milkStages).optional(),
  state: z.enum(statuses.inventoryStates).optional(),
  facility: z.string().max(100).optional(),
  storageUnit: z.string().max(30).optional(),
  donor: objectId.optional(),
  batch: objectId.optional(),
  assigned: z.enum(['true', 'false']).optional(),
  q: z.string().max(60).optional(),
});

const eligibleDonations = z.object({
  assigned: z.enum(['true', 'false']).optional(),
  donor: objectId.optional(),
  q: z.string().max(60).optional(),
});

const discard = z.object({ reason: trimmed(500) });

// ---------- Batches ----------

const listBatches = z.object({
  ...pagination,
  status: z.enum(statuses.batchStatuses).optional(),
  stage: z.enum(statuses.milkStages).optional(),
  donor: objectId.optional(),
  storageUnit: z.string().max(30).optional(),
  q: z.string().max(60).optional(),
});

// Whole donation records (Stage B, unassigned) selected by staff. The server
// computes the batch total from the stored volumes; no total is accepted.
const createBatch = z.object({
  donationIds: z.array(objectId).min(1, 'Choose at least one donation').max(200),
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
// Completing pasteurization moves the batch to a Pasteurized fridge, which is required.
const pasteurizationStep = processStep
  .extend({
    storageUnitId: objectId.optional(),
    machine: z.string().trim().max(120).optional(),
    startedAt: pastDate.optional(),
    completedAt: pastDate.optional(),
    temperatureC: z.coerce.number().min(0).max(120).optional(),
    holdMinutes: z.coerce.number().min(0).max(600).optional(),
  })
  .refine((v) => v.status !== 'Completed' || (v.machine && v.machine.length > 0), { message: 'Enter the pasteurizer used', path: ['machine'] })
  .refine((v) => v.status !== 'Completed' || v.temperatureC != null, { message: 'Enter the recorded temperature', path: ['temperatureC'] })
  .refine((v) => v.status !== 'Completed' || v.holdMinutes != null, { message: 'Enter the recorded holding time', path: ['holdMinutes'] })
  .refine((v) => !v.startedAt || !v.completedAt || v.completedAt >= v.startedAt, { message: 'Completion cannot be before the start', path: ['completedAt'] })
  .refine((v) => v.status !== 'Completed' || v.storageUnitId, { message: 'Choose the Pasteurized fridge for the batch', path: ['storageUnitId'] });
// Expiration on approval: the shelf life in months from the approved storage
// policy (PASTEURIZED_SHELF_LIFE_MONTHS when configured, otherwise entered by
// staff), counted from the pasteurization date. A directly entered date is
// still accepted. The service checks one of them is available.
const approval = z
  .object({
    decision: z.enum(['Approved', 'Rejected']),
    notes: z.string().trim().max(2000).optional(),
    shelfLifeMonths: z.coerce.number().positive('Enter the shelf life in months').max(120).optional(),
    expirationDate: z.coerce.date().optional(),
  })
  .refine((v) => v.decision !== 'Approved' || !v.expirationDate || v.expirationDate.getTime() > Date.now(), {
    message: 'Enter a future expiration date from the official protocol',
    path: ['expirationDate'],
  })
  .refine((v) => v.decision !== 'Rejected' || (v.notes && v.notes.length > 0), { message: 'Give a reason for rejection', path: ['notes'] });

// ---------- Storage units ----------

const unitBody = {
  name: trimmed(100),
  storageType: z.enum(statuses.storageTypes, { message: 'Choose Unpasteurized or Pasteurized' }),
  capacityMl: z.coerce.number({ message: 'Enter the maximum capacity in mL' }).int('Use whole mL').positive('Capacity must be greater than 0').max(10000000),
  // Occupied and remaining capacity are computed from inventory; they are never accepted.
};
// The fridge form asks for name, storage type, capacity limit and active state.
// Code and facility are filled in by the server. Unknown keys are stripped by zod.
const createUnit = z.object({
  name: unitBody.name,
  storageType: unitBody.storageType,
  capacityMl: unitBody.capacityMl,
  active: z.boolean().default(true),
});
// Edit accepts name, capacity and active state. Code, facility and storage type
// are never changed by an edit, so stored milk keeps pointing at the same kind
// of fridge. Unknown keys are stripped by zod.
const updateUnit = z.object({
  name: unitBody.name.optional(),
  capacityMl: unitBody.capacityMl.optional(),
  active: z.boolean().optional(),
});

// Scanned batch or donation QR payload ("milklink:batch:<token>",
// "milklink:donation:<token>"); parsed by batchQrService.
const qrResolve = z.object({ payload: z.string().trim().min(1, 'Scan a QR code').max(200) });

module.exports = {
  qrResolve,
  createSchedule,
  listSchedules,
  donorLookup,
  assign,
  personnelLookup,
  reschedule,
  reason,
  createDonation,
  correctVolume,
  listDonations,
  listInventory,
  eligibleDonations,
  discard,
  createUnit,
  updateUnit,
  listBatches,
  createBatch,
  labStep,
  processStep,
  pasteurizationStep,
  approval,
};
