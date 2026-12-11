const express = require('express');
const c = require('../controllers/operationsController');
const { authenticate, requireRole, requirePermission, requireProfile } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/operationsValidators');

const id = validate(idParam, 'params');
const collection = requirePermission('collection.manage');

// Schedules: donors request and manage their own; staff manage all in scope.
const schedules = express.Router();
schedules.use(authenticate());
schedules.get('/mine', requireProfile('donor'), c.mySchedules);
schedules.post('/', validate(v.createSchedule), c.createSchedule); // service checks donor vs staff
schedules.get('/', collection, validate(v.listSchedules, 'query'), c.listSchedules);
schedules.get('/personnel', collection, c.personnel);
schedules.get('/donors', collection, validate(v.donorLookup, 'query'), c.eligibleDonors);
schedules.post('/:id/confirm', id, collection, c.confirmSchedule);
schedules.post('/:id/reject', id, collection, validate(v.reason), c.rejectSchedule);
schedules.post('/:id/complete', id, collection, c.completeSchedule);
schedules.post('/:id/assign', id, collection, validate(v.assign), c.assignSchedule);
schedules.post('/:id/reschedule', id, validate(v.reschedule), c.rescheduleSchedule);
schedules.post('/:id/cancel', id, validate(v.reason), c.cancelSchedule);
schedules.post('/:id/missed', id, collection, validate(v.reason), c.missSchedule);

const donations = express.Router();
donations.use(authenticate());
donations.get('/mine', requireProfile('donor'), c.myDonations);
donations.post('/', collection, validate(v.createDonation), c.createDonation);
donations.get('/', requirePermission('collection.manage', 'storage.manage', 'laboratory.manage', 'donors.manage'), validate(v.listDonations, 'query'), c.listDonations);
donations.get('/:id', id, requirePermission('collection.manage', 'storage.manage', 'laboratory.manage', 'donors.manage'), c.getDonation);
donations.post('/:id/receive', id, requirePermission('storage.manage'), validate(v.receive), c.receiveDonation);
donations.patch('/:id/screening', id, requirePermission('laboratory.manage', 'donors.manage'), validate(v.screening), c.setScreening);
donations.post('/:id/waiver', id, collection, handleUpload(upload.single('file')), c.attachWaiver);

const inventory = express.Router();
inventory.use(authenticate());
inventory.get('/', requirePermission('storage.manage', 'inventory.manage', 'collection.manage', 'laboratory.manage', 'pasteurization.manage'), validate(v.listInventory, 'query'), c.listInventory);
inventory.get('/summary', requirePermission('storage.manage', 'inventory.manage', 'laboratory.manage'), c.inventorySummary);
inventory.post('/transfers', requirePermission('storage.manage'), validate(v.startTransfer), c.startTransfer);
inventory.post('/transfers/confirm', requirePermission('storage.manage'), validate(v.transferIds), c.confirmTransfer);
inventory.post('/transfers/cancel', requirePermission('storage.manage'), validate(v.transferIds), c.cancelTransfer);
inventory.post('/expire', requirePermission('inventory.manage', 'storage.manage'), c.expireInventory);
inventory.get('/:id', id, requirePermission('storage.manage', 'inventory.manage', 'collection.manage', 'laboratory.manage'), c.getInventory);

const storageUnits = express.Router();
storageUnits.use(authenticate());
storageUnits.get('/', requireRole('Staff', 'Admin', 'SuperAdmin'), c.listUnits);
storageUnits.post('/', requireRole('Admin', 'SuperAdmin'), validate(v.createUnit), c.createUnit);
storageUnits.patch('/:id', id, requireRole('Admin', 'SuperAdmin'), validate(v.updateUnit), c.updateUnit);

// Batches: pasteurization staff run the process, laboratory staff record tests,
// and only admins give final approval.
const pasteurization = requirePermission('pasteurization.manage');
const lab = requirePermission('laboratory.manage');
const batches = express.Router();
batches.use(authenticate());
batches.get('/eligible-bags', pasteurization, c.eligibleBags);
batches.get('/', requirePermission('pasteurization.manage', 'laboratory.manage', 'inventory.manage', 'storage.manage'), validate(v.listBatches, 'query'), c.listBatches);
batches.get('/:id', id, requirePermission('pasteurization.manage', 'laboratory.manage', 'inventory.manage', 'storage.manage'), c.getBatch);
batches.post('/', pasteurization, validate(v.createBatch), c.createBatch);
batches.delete('/:id', id, pasteurization, c.deleteBatch);
batches.post('/:id/start', id, pasteurization, c.startBatch);
batches.post('/:id/pre-pasteurization', id, lab, validate(v.labStep), c.preLab);
batches.post('/:id/pasteurization', id, pasteurization, validate(v.processStep), c.pasteurization);
batches.post('/:id/post-pasteurization', id, lab, validate(v.labStep), c.postLab);
batches.post('/:id/cooling', id, pasteurization, validate(v.coolingStep), c.cooling);
batches.post('/:id/approval', id, requireRole('Admin', 'SuperAdmin'), validate(v.approval), c.approval);

module.exports = { schedules, donations, inventory, storageUnits, batches };
