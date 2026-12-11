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
donors.use(requirePermission('donors.manage'));
donors.get('/', validate(v.listDonors, 'query'), c.listDonors);
donors.get('/:id', id, c.getDonor);
donors.patch('/:id', id, validate(v.donorStaffUpdate), c.updateDonor);
donors.post('/:id/children', id, validate(v.child), c.addChild);
donors.patch('/:id/eligibility', id, validate(v.eligibility), c.setEligibility);
donors.post('/:id/archive', id, c.archiveDonor);
donors.post('/:id/account', id, c.issueDonorAccount);

const recipients = express.Router();
recipients.use(authenticate());
recipients.get('/me', requireProfile('recipient'), c.myRecipient);
recipients.patch('/me', requireProfile('recipient'),validate(v.recipientSelfUpdate), c.updateMyRecipient);
recipients.get('/', requirePermission('recipients.manage', 'requests.manage'), validate(v.listRecipients, 'query'), c.listRecipients);
recipients.get('/:id', id, requirePermission('recipients.manage', 'requests.manage'), c.getRecipient);
recipients.use(requirePermission('recipients.manage'));
recipients.patch('/:id', id, validate(v.recipientSelfUpdate), c.updateRecipient);
recipients.put('/:id/assessment', id, validate(v.assessment), c.setAssessment);
recipients.post('/:id/archive', id, c.archiveRecipient);
recipients.post('/:id/account', id, c.issueRecipientAccount);

module.exports = { donors, recipients };
