// UI-2: public website settings.
const { SiteSettings } = require('../models');
const audit = require('../services/auditService');
const { ok } = require('../utils/response');
const { publicView } = require('../utils/siteRules');

async function current() {
  return SiteSettings.findOne({ key: 'site' }).lean();
}

module.exports = {
  /** Public: only the sections an admin has filled in. */
  async getPublic(req, res) {
    res.set('Cache-Control', 'public, max-age=60');
    ok(res, publicView(await current()));
  },

  /** Admin: everything, including empty fields, for editing. */
  async getAdmin(req, res) {
    ok(res, (await current()) || { sections: {}, faqs: [], contact: {}, footerNote: '' });
  },

  async update(req, res) {
    const input = req.valid.body;
    const set = { updatedBy: req.user._id };
    for (const [k, v] of Object.entries(input.sections || {})) set[`sections.${k}`] = v;
    for (const [k, v] of Object.entries(input.contact || {})) set[`contact.${k}`] = v;
    if (input.faqs) set.faqs = input.faqs;
    if (input.footerNote !== undefined) set.footerNote = input.footerNote;
    const doc = await SiteSettings.findOneAndUpdate({ key: 'site' }, { $set: set }, { upsert: true, returnDocument: 'after', runValidators: true }).lean();
    await audit.log({
      req,
      action: 'site.updated',
      entityType: 'SiteSettings',
      entityId: doc._id,
      details: { fields: Object.keys(set).filter((k) => k !== 'updatedBy') },
    });
    ok(res, doc);
  },
};
