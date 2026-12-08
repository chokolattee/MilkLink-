const authService = require('../services/authService');
const accountService = require('../services/accountService');
const setupService = require('../services/setupService');
const { legal } = require('../config/contracts');
const { ok, created } = require('../utils/response');
const { requestMeta } = require('../utils/query');

module.exports = {
  async login(req, res) {
    ok(res, await authService.login(req.valid.body, req, requestMeta(req)));
  },
  async refresh(req, res) {
    ok(res, await authService.refresh(req.valid.body.refreshToken, requestMeta(req)));
  },
  async logout(req, res) {
    const { refreshToken, allDevices } = req.valid.body;
    await authService.logout(req, refreshToken, { allDevices });
    ok(res, { loggedOut: true });
  },
  async me(req, res) {
    ok(res, await accountService.getMe(req.user._id));
  },
  async legalVersions(req, res) {
    ok(res, { termsVersion: legal.termsVersion, privacyVersion: legal.privacyVersion, emailConsent: legal.emailConsent });
  },
  async acceptLegal(req, res) {
    ok(res, await authService.acceptLegal(req, req.valid.body));
  },
  async changePassword(req, res) {
    ok(res, await authService.changePassword(req, req.valid.body, requestMeta(req)));
  },
  async setupStatus(req, res) {
    ok(res, { setupRequired: await setupService.isSetupRequired() });
  },
  async setupSuperAdmin(req, res) {
    const user = await setupService.createSuperAdmin(req, req.get('x-setup-secret'), req.valid.body);
    created(res, { user, message: 'SuperAdmin created. Remove SETUP_SECRET from the environment now.' });
  },
};
