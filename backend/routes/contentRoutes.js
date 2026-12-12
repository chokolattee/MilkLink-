const express = require('express');
const c = require('../controllers/contentController');
const { authenticate, optionalAuth, requirePermission, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/contentValidators');
const { MANAGE_PERMISSION } = require('../utils/contentRules');

const type = validate(v.typeParam, 'params');
const typeId = validate(v.typeIdParam, 'params');
const list = validate(v.listContent, 'query');
// Admins and SuperAdmins always pass; Staff need the content.manage permission.
const manager = requirePermission(MANAGE_PERMISSION);
// Picks the body schema for the content type in the URL.
const body = (kind) => (req, res, next) => validate(v.schemas[req.params.type][kind])(req, res, next);

// Portal summary for the signed-in user.
const dashboard = express.Router();
dashboard.get('/', authenticate(), c.dashboard);

// Published content. Works signed out (public items only) or signed in (audience-targeted).
const content = express.Router();
content.get('/events/mine', authenticate(), c.myEvents);
content.post('/events/:id/register', validate(idParam, 'params'), authenticate(), c.register);
content.post('/events/:id/unregister', validate(idParam, 'params'), authenticate(), c.unregister);

// Content management (categories, tags, content items, cover images).
content.get('/admin/taxonomy/:kind', authenticate(), manager, validate(v.taxonomyKind, 'params'), validate(v.taxonomyList, 'query'), c.taxonomy);
content.post('/admin/taxonomy', authenticate(), manager, validate(v.taxonomyCreate), c.createTaxonomy);
content.patch('/admin/events/:id/attendance', validate(idParam, 'params'), authenticate(), manager, validate(v.attendance), c.attendance);
content.get('/admin/:type', authenticate(), manager, type, list, c.adminList);
content.get('/admin/:type/:id', authenticate(), manager, typeId, c.adminGet);
content.post('/admin/:type', authenticate(), manager, type, body('create'), c.create);
content.patch('/admin/:type/:id', authenticate(), manager, typeId, body('update'), c.update);
content.post('/admin/:type/:id/publish', authenticate(), manager, typeId, c.publish);
content.post('/admin/:type/:id/archive', authenticate(), manager, typeId, c.archive);
// Permanent delete: the item and its uploaded images. Admins only; staff with
// content.manage can still archive, which is the reversible option.
content.delete('/admin/:type/:id', authenticate(), requireRole('Admin', 'SuperAdmin'), typeId, c.remove);
content.post('/admin/:type/:id/cover', authenticate(), manager, typeId, handleUpload(upload.single('file')), c.cover);
content.delete('/admin/:type/:id/cover', authenticate(), manager, typeId, c.removeCover);
// Gallery images: several files per call in the "files" field; one removed at a time.
content.post('/admin/:type/:id/images', authenticate(), manager, typeId, handleUpload(upload.array('files', 10)), c.addImages);
content.delete('/admin/:type/:id/images/:fileId', authenticate(), manager, validate(v.typeImageParam, 'params'), c.removeImage);

content.get('/:type/facets', optionalAuth, type, c.facets);
content.get('/:type', optionalAuth, type, list, c.list);
content.get('/:type/:id', optionalAuth, typeId, c.get);

module.exports = { dashboard, content };
