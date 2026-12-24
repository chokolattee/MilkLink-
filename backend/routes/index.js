const express = require('express');
const mongoose = require('mongoose');
const { ok } = require('../utils/response');
const authRoutes = require('./authRoutes');
const users = require('./userRoutes');
const { donorApplications, recipientApplications } = require('./applicationRoutes');
const { donors, recipients } = require('./profileRoutes');
const { files, notifications, auditLogs } = require('./miscRoutes');
const ops = require('./operationsRoutes');

const router = express.Router();

router.get('/health', (req, res) => {
  ok(res, {
    status: 'ok',
    database: mongoose.connection.readyState === 1 ? 'connected' : 'disconnected',
    time: new Date().toISOString(),
  });
});

router.use('/setup', authRoutes.setup);
router.use('/auth', authRoutes.auth);
router.use('/account', authRoutes.account);
router.use('/users', users);
router.use('/donor-applications', donorApplications);
router.use('/recipient-applications', recipientApplications);
router.use('/donors', donors);
router.use('/recipients', recipients);
router.use('/profile-qr', require('./qrRoutes'));
router.use('/schedules', ops.schedules);
router.use('/donations', ops.donations);
router.use('/inventory', ops.inventory);
router.use('/storage-units', ops.storageUnits);
router.use('/outposts', require('./outpostRoutes'));
router.use('/batches', ops.batches);
router.use('/requests', require('./requestRoutes'));
const contentRoutes = require('./contentRoutes');
router.use('/dashboard', contentRoutes.dashboard);
router.use('/content', contentRoutes.content);
router.use('/reports', require('./reportRoutes'));
router.use('/site', require('./siteRoutes'));
router.use('/chat', require('./chatRoutes'));
router.use('/files', files);
router.use('/notifications', notifications);
router.use('/audit-logs', auditLogs);

module.exports = router;
