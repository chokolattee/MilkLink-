const express = require('express');
const c = require('../controllers/operationsController');
const { authenticate, requirePermission, requireStaffPermission, requireProfile } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/operationsValidators');

const id = validate(idParam, 'params');
// Each check names "<module>:<action>": the account needs module access and that action.
const can = (...grants) => requirePermission(...grants);

// Schedules: donors request and manage their own; staff act per assigned action.
const schedules = express.Router();
schedules.use(authenticate());
schedules.get('/mine', requireProfile('donor'), c.mySchedules);
// Donors create their own; staff need schedules:create (service checks donor vs staff).
schedules.post('/', requireStaffPermission('schedules:create'), validate(v.createSchedule), c.createSchedule);
schedules.get('/', can('schedules:view'), validate(v.listSchedules, 'query'), c.listSchedules);
schedules.get('/personnel', can('schedules:assign'), validate(v.personnelLookup, 'query'), c.personnel);
schedules.get('/donors', can('schedules:create'), validate(v.donorLookup, 'query'), c.eligibleDonors);
// After the fixed paths above, so '/personnel' and '/donors' are not read as ids.
schedules.get('/:id', id, can('schedules:view'), c.getSchedule);
schedules.post('/:id/confirm', id, can('schedules:approve'), c.confirmSchedule);
schedules.post('/:id/reject', id, can('schedules:reject'), validate(v.reason), c.rejectSchedule);
schedules.post('/:id/complete', id, can('schedules:edit'), c.completeSchedule);
schedules.post('/:id/assign', id, can('schedules:assign'), validate(v.assign), c.assignSchedule);
// Donors reschedule and cancel their own; staff need schedules:edit.
schedules.post('/:id/reschedule', id, requireStaffPermission('schedules:edit'), validate(v.reschedule), c.rescheduleSchedule);
schedules.post('/:id/cancel', id, requireStaffPermission('schedules:edit'), validate(v.reason), c.cancelSchedule);
schedules.post('/:id/missed', id, can('schedules:edit'), validate(v.reason), c.missSchedule);

const donations = express.Router();
donations.use(authenticate());
donations.get('/mine', requireProfile('donor'), c.myDonations);
donations.post('/', can('donations:create'), validate(v.createDonation), c.createDonation);
donations.get('/', can('donations:view'), validate(v.listDonations, 'query'), c.listDonations);
donations.get('/:id', id, can('donations:view'), c.getDonation);
donations.post('/:id/receive', id, can('donations:edit'), validate(v.receive), c.receiveDonation);
donations.patch('/:id/screening', id, can('donations:review'), validate(v.screening), c.setScreening);
donations.post('/:id/waiver', id, can('donations:edit'), handleUpload(upload.single('file')), c.attachWaiver);

// Inventory is read-only here; stock changes happen through donations, batches and dispensing.
const inventory = express.Router();
inventory.use(authenticate());
inventory.get('/', can('storage:view', 'batches:view', 'dispensing:view'), validate(v.listInventory, 'query'), c.listInventory);
inventory.get('/collections', can('storage:view'), validate(v.listStoredCollections, 'query'), c.storedCollections);
inventory.get('/summary', can('storage:view', 'dispensing:view'), c.inventorySummary);
inventory.get('/:id', id, can('storage:view', 'batches:view', 'dispensing:view'), c.getInventory);

const storageUnits = express.Router();
storageUnits.use(authenticate());
// Pickers in donations and batches need the list too.
storageUnits.get('/', can('storage:view', 'donations:edit', 'batches:view'), c.listUnits);
storageUnits.post('/', can('storage:create'), validate(v.createUnit), c.createUnit);
storageUnits.patch('/:id', id, can('storage:edit'), validate(v.updateUnit), c.updateUnit);

// Batches: create/edit run the process, review records laboratory tests,
// approve gives final release, delete removes a batch that has not started.
const batches = express.Router();
batches.use(authenticate());
batches.get('/eligible-bags', can('batches:create'), c.eligibleBags);
batches.get('/', can('batches:view'), validate(v.listBatches, 'query'), c.listBatches);
batches.get('/:id', id, can('batches:view'), c.getBatch);
batches.post('/', can('batches:create'), validate(v.createBatch), c.createBatch);
batches.delete('/:id', id, can('batches:delete'), c.deleteBatch);
batches.post('/:id/start', id, can('batches:edit'), c.startBatch);
batches.post('/:id/pre-pasteurization', id, can('batches:review'), validate(v.labStep), c.preLab);
batches.post('/:id/pasteurization', id, can('batches:edit'), validate(v.pasteurizationStep), c.pasteurization);
batches.post('/:id/post-pasteurization', id, can('batches:review'), validate(v.labStep), c.postLab);
batches.post('/:id/cooling', id, can('batches:edit'), validate(v.coolingStep), c.cooling);
batches.post('/:id/approval', id, can('batches:approve'), validate(v.approval), c.approval);

module.exports = { schedules, donations, inventory, storageUnits, batches };
