// Decides who may see a stored file and issues short-lived access links.
const mongoose = require('mongoose');
const { File, Donor, DonorApplication, Recipient, RecipientApplication, Request, Donation, User } = require('../models');
const ApiError = require('../utils/ApiError');
const { isSuperAdmin, hasPermission, isDonorAccount, isRecipientAccount } = require('../utils/permissions');
const storage = require('./storageService');
const audit = require('./auditService');

const DONOR_PERMS = ['donors.manage', 'collection.manage'];
const RECIPIENT_PERMS = ['recipients.manage', 'requests.manage'];

/** Returns { ownerUserId, domain } for the record a file belongs to. */
async function resolveOwnership(file) {
  const { model, id } = file.related || {};
  if (!model || !id) return { ownerUserId: null, domain: null };
  switch (model) {
    case 'User':
      return { ownerUserId: id, domain: 'user' };
    case 'Donor': {
      const d = await Donor.findById(id).select('user');
      return { ownerUserId: d && d.user, domain: 'donor' };
    }
    case 'DonorApplication': {
      const a = await DonorApplication.findById(id).select('donor').populate('donor', 'user');
      return { ownerUserId: a && a.donor && a.donor.user, domain: 'donor' };
    }
    case 'Donation': {
      const d = await Donation.findById(id).select('donor').populate('donor', 'user');
      return { ownerUserId: d && d.donor && d.donor.user, domain: 'donor' };
    }
    case 'Recipient': {
      const r = await Recipient.findById(id).select('user');
      return { ownerUserId: r && r.user, domain: 'recipient' };
    }
    case 'RecipientApplication': {
      const a = await RecipientApplication.findById(id).select('recipient').populate('recipient', 'user');
      return { ownerUserId: a && a.recipient && a.recipient.user, domain: 'recipient' };
    }
    case 'Request': {
      const r = await Request.findById(id).select('recipient').populate('recipient', 'user');
      return { ownerUserId: r && r.recipient && r.recipient.user, domain: 'recipient' };
    }
    default:
      return { ownerUserId: null, domain: 'content' };
  }
}

async function canAccess(user, file) {
  if (!file || file.deletedAt) return false;
  if (!file.sensitive) return true;
  if (!user) return false;
  if (isSuperAdmin(user)) return true; // Admin and Staff need a matching permission below
  if (file.uploadedBy && String(file.uploadedBy) === String(user._id)) return true;

  const { ownerUserId, domain } = await resolveOwnership(file);
  if (ownerUserId && String(ownerUserId) === String(user._id)) return true;
  if (domain === 'donor') return hasPermission(user, ...DONOR_PERMS);
  if (domain === 'recipient') return hasPermission(user, ...RECIPIENT_PERMS);
  // User Management shows staff and admin pictures.
  if (domain === 'user' && file.category === 'profile-image' && hasPermission(user, 'users:view')) return true;
  if (domain === 'user' && file.category === 'profile-image') {
    // Staff may see profile images of the people they serve.
    // Donor/recipient owners are identified by their linked profiles, not the role name.
    const owner = await User.findById(ownerUserId).select('role donor recipient');
    if (isDonorAccount(owner) && hasPermission(user, ...DONOR_PERMS)) return true;
    if (isRecipientAccount(owner) && hasPermission(user, ...RECIPIENT_PERMS)) return true;
  }
  return false;
}

/** Loads a file the user may access; unknown and forbidden look the same (404). */
async function getAccessibleFile(user, fileId) {
  if (!mongoose.isValidObjectId(fileId)) throw ApiError.notFound('File not found');
  const file = await File.findById(fileId);
  if (!(await canAccess(user, file))) throw ApiError.notFound('File not found');
  return file;
}

/** Issues a short-lived link and audits access to sensitive files. */
async function issueLink(file, { req, actor, download = false, reason = 'file.accessed' }) {
  const link = storage.accessUrl(file, { attachment: download });
  if (file.sensitive) {
    await audit.log({ req, actor, action: reason, entityType: 'File', entityId: file._id, details: { category: file.category, download } });
  }
  return { url: link.url, expiresAt: link.expiresAt, filename: file.originalFilename, mimeType: file.mimeType };
}

module.exports = { canAccess, getAccessibleFile, issueLink, resolveOwnership };
