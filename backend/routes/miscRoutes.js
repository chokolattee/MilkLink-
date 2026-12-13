const express = require('express');
const c = require('../controllers/miscController');
const { authenticate, requirePermission, requireStaffPermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { z, objectId, pagination } = require('../validators/common');
const { categories } = require('../config/fileCategories');
const { idParam } = require('../validators/applicationValidators');

const id = validate(idParam, 'params');

const files = express.Router();
files.use(authenticate());
files.post(
  '/',
  handleUpload(upload.single('file')),
  validate(z.object({ category: z.enum(Object.keys(categories)), relatedId: objectId.optional() })),
  c.uploadFile
);
files.get('/:id', id, c.getFile);
files.get('/:id/access', id, c.fileAccess);
files.delete('/:id', id, c.deleteFile);

const notifications = express.Router();
// Donors and recipients always have notifications; staff and admin accounts need the Notifications module.
notifications.use(authenticate(), requireStaffPermission('notifications:view'));
notifications.get('/', validate(z.object({ ...pagination, unreadOnly: z.enum(['true', 'false']).optional() }), 'query'), c.listNotifications);
notifications.patch('/read-all', c.markAllRead);
notifications.get('/channels', c.channels);
const device = z.object({ token: z.string().min(10).max(4096), platform: z.enum(['android', 'web', 'ios']).default('android') });
notifications.post('/devices', validate(device), c.registerDevice);
notifications.post('/devices/remove', validate(device.pick({ token: true })), c.unregisterDevice);
notifications.patch('/:id/read', id, c.markRead);

const auditLogs = express.Router();
auditLogs.use(authenticate(), requirePermission('audit-logs:view'));
auditLogs.get(
  '/',
  validate(
    z.object({
      ...pagination,
      actor: objectId.optional(),
      action: z.string().max(80).optional(),
      q: z.string().max(80).optional(),
      entityType: z.string().max(60).optional(),
      entityId: objectId.optional(),
      from: z.coerce.date().optional(),
      to: z.coerce.date().optional(),
    }),
    'query'
  ),
  c.listAudit
);

module.exports = { files, notifications, auditLogs };
