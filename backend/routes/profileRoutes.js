const express = require('express');
const c = require('../controllers/profileController');
const { authenticate, requireProfile, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const v = require('../validators/applicationValidators');
const av = require('../validators/addressValidators');

const id = validate(v.idParam, 'params');

const donors = express.Router();
donors.use(authenticate());
donors.get('/me', requireProfile('donor'), c.myDonor);
donors.patch('/me', requireProfile('donor'),validate(v.donorSelfUpdate), c.updateMyDonor);
// Pickup address book (the donor's own addresses only).
const addrId = validate(av.addressId, 'params');
donors.get('/me/addresses', requireProfile('donor'), c.myAddresses);
donors.post('/me/addresses', requireProfile('donor'), validate(av.address), c.addAddress);
donors.patch('/me/addresses/:addressId', requireProfile('donor'), addrId, validate(av.address), c.updateAddress);
donors.post('/me/addresses/:addressId/default', requireProfile('donor'), addrId, c.setDefaultAddress);
donors.delete('/me/addresses/:addressId', requireProfile('donor'), addrId, c.removeAddress);
// Staff and admin: module access plus the named action. Account Distribution
// lists and issues accounts from the same records.
donors.get('/', requirePermission('donors:view', 'accounts:view'), validate(v.listDonors, 'query'), c.listDonors);
donors.get('/:id', id, requirePermission('donors:view', 'accounts:view'), c.getDonor);
donors.patch('/:id', id, requirePermission('donors:edit'), validate(v.donorStaffUpdate), c.updateDonor);
donors.post('/:id/children', id, requirePermission('donors:edit'), validate(v.child), c.addChild);
donors.patch('/:id/eligibility', id, requirePermission('donors:review'), validate(v.eligibility), c.setEligibility);
donors.post('/:id/archive', id, requirePermission('donors:archive'), c.archiveDonor);
donors.post('/:id/account', id, requirePermission('accounts:create'), c.issueDonorAccount);

const recipients = express.Router();
recipients.use(authenticate());
recipients.get('/me', requireProfile('recipient'), c.myRecipient);
recipients.patch('/me', requireProfile('recipient'),validate(v.recipientSelfUpdate), c.updateMyRecipient);
// Request staff pick recipients when filing requests.
const recipientReaders = ['recipients:view', 'requests:create', 'accounts:view'];
recipients.get('/', requirePermission(...recipientReaders), validate(v.listRecipients, 'query'), c.listRecipients);
recipients.get('/:id', id, requirePermission(...recipientReaders, 'requests:view'), c.getRecipient);
recipients.patch('/:id', id, requirePermission('recipients:edit'), validate(v.recipientSelfUpdate), c.updateRecipient);
recipients.put('/:id/assessment', id, requirePermission('recipients:review'), validate(v.assessment), c.setAssessment);
recipients.post('/:id/archive', id, requirePermission('recipients:archive'), c.archiveRecipient);
recipients.post('/:id/account', id, requirePermission('accounts:create'), c.issueRecipientAccount);

module.exports = { donors, recipients };
