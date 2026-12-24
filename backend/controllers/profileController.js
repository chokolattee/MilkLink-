// Donor and recipient records.
const donorService = require('../services/donorService');
const recipientService = require('../services/recipientService');
const accountService = require('../services/accountService');
const addressBook = require('../services/addressBookService');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

module.exports = {
  // Donors
  async listDonors(req, res) {
    const { items, meta } = await donorService.listDonors(req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  },
  async myDonor(req, res) {
    const donor = await donorService.getMyDonor(req.user);
    ok(res, await donorService.getDonorView(donor._id));
  },
  async updateMyDonor(req, res) {
    ok(res, await donorService.updateDonor(req, req.user.donor, req.valid.body));
  },
  // Pickup address book
  async myAddresses(req, res) {
    ok(res, await addressBook.list(req.user));
  },
  async addAddress(req, res) {
    created(res, await addressBook.add(req, req.valid.body));
  },
  async updateAddress(req, res) {
    ok(res, await addressBook.update(req, req.valid.params.addressId, req.valid.body));
  },
  async setDefaultAddress(req, res) {
    ok(res, await addressBook.setDefault(req, req.valid.params.addressId));
  },
  async removeAddress(req, res) {
    ok(res, await addressBook.remove(req, req.valid.params.addressId));
  },
  async getDonor(req, res) {
    ok(res, await donorService.getDonorView(req.params.id));
  },
  async updateDonor(req, res) {
    ok(res, await donorService.updateDonor(req, req.params.id, req.valid.body));
  },
  async addChild(req, res) {
    created(res, await donorService.addChild(req, req.params.id, req.valid.body));
  },
  async setEligibility(req, res) {
    await donorService.setEligibility(req, req.params.id, req.valid.body);
    ok(res, await donorService.getDonorView(req.params.id));
  },
  async archiveDonor(req, res) {
    ok(res, await donorService.archiveDonor(req, req.params.id));
  },
  async issueDonorAccount(req, res) {
    created(res, await accountService.issueProfileAccount(req, 'donor', req.params.id));
  },

  // Recipients
  async listRecipients(req, res) {
    const { items, meta } = await recipientService.listRecipients(req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  },
  async myRecipient(req, res) {
    ok(res, await recipientService.getMyRecipient(req.user));
  },
  async updateMyRecipient(req, res) {
    ok(res, await recipientService.updateRecipient(req, req.user.recipient, req.valid.body));
  },
  async getRecipient(req, res) {
    ok(res, await recipientService.getRecipient(req.params.id));
  },
  async updateRecipient(req, res) {
    ok(res, await recipientService.updateRecipient(req, req.params.id, req.valid.body));
  },
  async setAssessment(req, res) {
    ok(res, await recipientService.setAssessment(req, req.params.id, req.valid.body));
  },
  async archiveRecipient(req, res) {
    ok(res, await recipientService.archiveRecipient(req, req.params.id));
  },
  async issueRecipientAccount(req, res) {
    created(res, await accountService.issueProfileAccount(req, 'recipient', req.params.id));
  },
};
