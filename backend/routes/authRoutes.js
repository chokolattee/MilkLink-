const express = require('express');
const c = require('../controllers/authController');
const account = require('../controllers/accountController');
const { authenticate } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { loginLimiter, setupLimiter } = require('../middleware/rateLimits');
const v = require('../validators/authValidators');

const pending = authenticate({ allowPendingActivation: true });

const setup = express.Router();
setup.get('/status', c.setupStatus);
setup.post('/superadmin', setupLimiter, validate(v.setup), c.setupSuperAdmin);

const auth = express.Router();
auth.post('/login', loginLimiter, validate(v.login), c.login);
auth.post('/refresh', validate(v.refresh), c.refresh);
auth.get('/legal', c.legalVersions);
// These work before activation so a first-time user can finish it.
auth.post('/logout', pending, validate(v.logout), c.logout);
auth.get('/me', pending, c.me);
auth.post('/accept-legal', pending, validate(v.acceptLegal), c.acceptLegal);
auth.post('/change-password', pending, validate(v.changePassword), c.changePassword);

const acct = express.Router();
acct.use(authenticate());
// Own account only: every handler reads req.user, never an id from the request.
acct.get('/me', account.getProfile);
acct.patch('/me', validate(v.updateMe), account.updateMe);
acct.post('/me/profile-image', handleUpload(upload.single('file')), account.uploadProfileImage);
acct.delete('/me/profile-image', account.removeProfileImage);

module.exports = { setup, auth, account: acct };
