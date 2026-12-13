const express = require('express');
const c = require('../controllers/contentController');
const { authenticate, optionalAuth, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/contentValidators');

const type = validate(v.typeParam, 'params');
const typeId = validate(v.typeIdParam, 'params');
// Detail reads accept the opaque ref used in page URLs.
const typeRef = validate(v.typeRefParam, 'params');
const list = validate(v.listContent, 'query');
// Content Management module: each route names its action. SuperAdmin always
// passes; Admin and Staff need the assigned action. PATCH also checks status
// changes (publish, unpublish, archive, restore) in the service.
const manager = requirePermission('content:view');
const can = (action) => requirePermission(`content:${action}`);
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
content.post('/admin/taxonomy', authenticate(), requirePermission('content:create', 'content:edit'), validate(v.taxonomyCreate), c.createTaxonomy);
content.patch('/admin/events/:id/attendance', validate(idParam, 'params'), authenticate(), can('edit'), validate(v.attendance), c.attendance);
content.get('/admin/:type', authenticate(), manager, type, list, c.adminList);
content.get('/admin/:type/:id', authenticate(), manager, typeRef, c.adminGet);
content.post('/admin/:type', authenticate(), can('create'), type, body('create'), c.create);
// Field edits need content:edit and status changes their own action (checked in the service).
content.patch('/admin/:type/:id', authenticate(), manager, typeId, body('update'), c.update);
content.post('/admin/:type/:id/publish', authenticate(), can('publish'), typeId, c.publish);
content.post('/admin/:type/:id/archive', authenticate(), can('archive'), typeId, c.archive);
// Permanent delete: the item and its uploaded images. Needs content:delete;
// archive is the reversible option.
content.delete('/admin/:type/:id', authenticate(), can('delete'), typeId, c.remove);
content.post('/admin/:type/:id/cover', authenticate(), requirePermission('content:create', 'content:edit'), typeId, handleUpload(upload.single('file')), c.cover);
content.delete('/admin/:type/:id/cover', authenticate(), can('edit'), typeId, c.removeCover);
// Gallery images: several files per call in the "files" field; one removed at a time.
content.post('/admin/:type/:id/images', authenticate(), requirePermission('content:create', 'content:edit'), typeId, handleUpload(upload.array('files', 10)), c.addImages);
content.delete('/admin/:type/:id/images/:fileId', authenticate(), can('edit'), validate(v.typeImageParam, 'params'), c.removeImage);

content.get('/:type/facets', optionalAuth, type, c.facets);
content.get('/:type', optionalAuth, type, list, c.list);
content.get('/:type/:id', optionalAuth, typeRef, c.get);

module.exports = { dashboard, content };
