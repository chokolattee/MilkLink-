// Loads the shared JSON contracts so backend enums match the Flutter apps.
const path = require('path');

const contractsDir = path.resolve(__dirname, '..', '..', 'shared', 'contracts');
const load = (name) => require(path.join(contractsDir, name));

module.exports = {
  roles: load('roles.json'),
  permissions: load('permissions.json'),
  statuses: load('statuses.json'),
  legal: load('legal.json'),
  donorApplication: load('donor-application.json'),
  recipientApplication: load('recipient-application.json'),
  logoPath: path.resolve(__dirname, '..', '..', 'shared', 'assets', 'images', 'milklink_logo.jpg'),
};
