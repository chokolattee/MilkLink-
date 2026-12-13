// Authorized document uploads attached to donor/recipient records, plus
// admin-only content media. Signatures and signed PDFs are system-only.
const mongoose = require('mongoose');
const { Donor, Recipient } = require('../models');
const ApiError = require('../utils/ApiError');
const { categories } = require('../config/fileCategories');
const { isSuperAdmin, hasPermission, PROFILE_CHECKS } = require('../utils/permissions');
const fileService = require('./fileService');
const fileAccess = require('./fileAccessService');
const audit = require('./auditService');

const PROFILE_RULES = {
  'donor-lab-document': { Model: Donor, model: 'Donor', ownerRole: 'Donor', ownerLink: 'donor', staffPerms: ['donors.manage'], list: 'medicalAttachments' },
  'donor-medical-attachment': { Model: Donor, model: 'Donor', ownerRole: 'Donor', ownerLink: 'donor', staffPerms: ['donors.manage'], list: 'medicalAttachments' },
  'recipient-prescription': { Model: Recipient, model: 'Recipient', ownerRole: 'Recipient', ownerLink: 'recipient', staffPerms: ['recipients.manage'], list: 'supportingDocuments' },
  'recipient-clinical-abstract': { Model: Recipient, model: 'Recipient', ownerRole: 'Recipient', ownerLink: 'recipient', staffPerms: ['recipients.manage'], list: 'supportingDocuments' },
  'recipient-supporting-document': { Model: Recipient, model: 'Recipient', ownerRole: 'Recipient', ownerLink: 'recipient', staffPerms: ['recipients.manage'], list: 'supportingDocuments' },
};
const CONTENT_CATEGORIES = ['announcement-cover', 'article-image', 'event-cover', 'educational-material'];

async function uploadDocument(req, { category, relatedId }, file) {
  if (!file) throw ApiError.badRequest('Attach a file in the "file" field');
  const cfg = categories[category];
  if (!cfg || cfg.system || category === 'profile-image') throw ApiError.badRequest('This category cannot be uploaded here');

  if (CONTENT_CATEGORIES.includes(category)) {
    if (!hasPermission(req.user, 'content:create', 'content:edit')) throw ApiError.forbidden();
    const doc = await fileService.createFile(file, category, { uploadedBy: req.user._id });
    await audit.log({ req, action: 'file.uploaded', entityType: 'File', entityId: doc._id, details: { category } });
    return doc;
  }

  const rule = PROFILE_RULES[category];
  // Owners may omit relatedId: their own linked profile is used.
  // Ownership comes from the linked profile, not the role name.
  const isOwnerRole = PROFILE_CHECKS[rule.ownerLink](req.user);
  const targetId = relatedId || (isOwnerRole ? req.user[rule.ownerLink] : null);
  if (!targetId || !mongoose.isValidObjectId(targetId)) throw ApiError.badRequest('relatedId is required');

  const isOwner = isOwnerRole && String(req.user[rule.ownerLink]) === String(targetId);
  if (!isOwner && !hasPermission(req.user, ...rule.staffPerms)) throw ApiError.forbidden();

  const profile = await rule.Model.findById(targetId).select('archivedAt');
  if (!profile) throw ApiError.notFound(`${rule.model} not found`);
  if (profile.archivedAt) throw ApiError.conflict(`Archived ${rule.model.toLowerCase()} records cannot receive documents`);

  const doc = await fileService.createFile(file, category, { uploadedBy: req.user._id, related: { model: rule.model, id: profile._id } });
  await rule.Model.updateOne({ _id: profile._id }, { $push: { [rule.list]: doc._id } });
  await audit.log({ req, action: 'file.uploaded', entityType: 'File', entityId: doc._id, details: { category, related: rule.model } });
  return doc;
}

async function getFileMeta(req, id) {
  return fileAccess.getAccessibleFile(req.user, id);
}

async function getAccessLink(req, id, { download }) {
  const file = await fileAccess.getAccessibleFile(req.user, id);
  return fileAccess.issueLink(file, { req, actor: req.user, download });
}

/** Uploader or SuperAdmin may delete; official-record files are always refused. */
async function removeFile(req, id) {
  const file = await fileAccess.getAccessibleFile(req.user, id);
  const isUploader = file.uploadedBy && String(file.uploadedBy) === String(req.user._id);
  if (!isUploader && !isSuperAdmin(req.user)) throw ApiError.forbidden();
  await fileService.deleteFile(file, req.user);
  const rule = PROFILE_RULES[file.category];
  if (rule && file.related && file.related.id) {
    await rule.Model.updateOne({ _id: file.related.id }, { $pull: { [rule.list]: file._id } });
  }
  await audit.log({ req, action: 'file.deleted', entityType: 'File', entityId: file._id, details: { category: file.category } });
  return { deleted: true };
}

module.exports = { uploadDocument, getFileMeta, getAccessLink, removeFile };
