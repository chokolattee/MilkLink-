const express = require('express');
const c = require('../controllers/contentController');
const { authenticate, optionalAuth, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/contentValidators');

const type = validate(v.typeParam, 'params');
const typeId = validate(v.typeIdParam, 'params');
const list = validate(v.listContent, 'query');
const admin = requireRole('Admin', 'SuperAdmin');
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

// Admin content management.
content.get('/admin/:type', authenticate(), admin, type, list, c.adminList);
content.get('/admin/:type/:id', authenticate(), admin, typeId, c.adminGet);
content.post('/admin/:type', authenticate(), admin, type, body('create'), c.create);
content.patch('/admin/:type/:id', authenticate(), admin, typeId, body('update'), c.update);
content.post('/admin/:type/:id/archive', authenticate(), admin, typeId, c.archive);
content.post('/admin/:type/:id/cover', authenticate(), admin, typeId, handleUpload(upload.single('file')), c.cover);
content.patch('/admin/events/:id/attendance', validate(idParam, 'params'), authenticate(), admin, validate(v.attendance), c.attendance);

content.get('/:type', optionalAuth, type, list, c.list);
content.get('/:type/:id', optionalAuth, typeId, c.get);

module.exports = { dashboard, content };
