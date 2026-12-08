import 'package:flutter/material.dart';

import '../../auth/auth_controller.dart';
import '../widgets.dart';

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  final _contactForm = GlobalKey<FormState>();
  late final TextEditingController _email;
  late final TextEditingController _contact;

  final _pwForm = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  String? _busy; // which section is saving
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    final u = widget.auth.user!;
    _email = TextEditingController(text: u.email ?? '');
    _contact = TextEditingController(text: u.contactNumber ?? '');
  }

  @override
  void dispose() {
    for (final c in [_email, _contact, _current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(String section, Future<void> Function() action, String successMessage) async {
    setState(() {
      _busy = section;
      _error = null;
      _success = null;
    });
    try {
      await action();
      if (mounted) setState(() => _success = successMessage);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _patchMe(Map<String, dynamic> body) async {
    final result = await widget.auth.api.patch('/account/me', body: body);
    widget.auth.updateUser(result.data as Map<String, dynamic>);
  }

  Future<void> _saveContact() async {
    if (!_contactForm.currentState!.validate()) return;
    await _run('contact', () => _patchMe({'email': _email.text.trim(), 'contactNumber': _contact.text.trim()}), 'Contact details saved.');
  }

  Future<void> _toggleEmail(bool enabled) =>
      _run('email', () => _patchMe({'emailNotifications': enabled}), enabled ? 'Email updates turned on.' : 'Email updates turned off.');

  Future<void> _changePassword() async {
    if (!_pwForm.currentState!.validate()) return;
    await _run('password', () async {
      await widget.auth.changePassword(_current.text, _next.text);
      _current.clear();
      _next.clear();
      _confirm.clear();
    }, 'Password changed. Other devices were signed out.');
  }

  Future<void> _logoutAll() async {
    final ok = await confirmDialog(context,
        title: 'Sign out everywhere?', message: 'This signs you out on every device, including this one.', confirm: 'Sign out');
    if (ok) await widget.auth.logout(allDevices: true);
  }

  Widget _section(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 160, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(v)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final u = widget.auth.user;
        if (u == null) return const SizedBox.shrink();
        return SingleChildScrollView(
          child: ResponsiveCenter(
            maxWidth: 720,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Account settings', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 16),
              if (_error != null) ErrorBanner(_error!),
              if (_success != null) InfoBanner(_success!, icon: Icons.check_circle_outline),
              _section('Account details', [
                _kv('Name', u.fullName),
                _kv('Username', u.username),
                _kv('Role', u.role),
                Row(children: [const SizedBox(width: 160, child: Text('Status', style: TextStyle(fontWeight: FontWeight.w600))), StatusBadge(u.accountStatus)]),
                if (u.isStaff) _kv('Permissions', u.permissions.map((p) => permissionLabels[p] ?? p).join(', ')),
                if (u.facilities.isNotEmpty) _kv('Facilities', u.facilities.join(', ')),
                if (u.outposts.isNotEmpty) _kv('Outposts', u.outposts.join(', ')),
              ]),
              _section('Contact details', [
                Form(
                  key: _contactForm,
                  child: Column(children: [
                    TextFormField(
                      controller: _contact,
                      decoration: const InputDecoration(labelText: 'Contact number'),
                      keyboardType: TextInputType.phone,
                      validator: Validators.phone,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _email,
                      decoration: const InputDecoration(labelText: 'Email address (optional)'),
                      keyboardType: TextInputType.emailAddress,
                      validator: Validators.optionalEmail,
                    ),
                    const SizedBox(height: 12),
                    PrimaryButton(label: 'Save contact details', loading: _busy == 'contact', onPressed: _saveContact),
                  ]),
                ),
              ]),
              _section('Notifications', [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: u.emailNotificationsEnabled,
                  onChanged: _busy == null ? _toggleEmail : null,
                  title: const Text('I agree to receive email notifications and updates from MilkLink.'),
                  subtitle: Text(u.email == null
                      ? 'Optional. Add an email address above to receive emails. In-app notifications always stay on.'
                      : 'Optional. In-app notifications always stay on.'),
                ),
              ]),
              _section('Change password', [
                Form(
                  key: _pwForm,
                  child: Column(children: [
                    PasswordField(controller: _current, label: 'Current password', validator: (v) => Validators.required(v, 'Current password')),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _next,
                      label: 'New password',
                      validator: (v) {
                        final p = Validators.passwordProblems(v ?? '', username: u.username);
                        return p.isEmpty ? null : 'Needs: ${p.join(', ')}';
                      },
                    ),
                    const SizedBox(height: 12),
                    PasswordField(controller: _confirm, label: 'Confirm new password', validator: (v) => v == _next.text ? null : 'Passwords do not match'),
                    const SizedBox(height: 12),
                    PrimaryButton(label: 'Change password', loading: _busy == 'password', onPressed: _changePassword),
                  ]),
                ),
              ]),
              _section('Consents', [
                _kv('Terms and Conditions', '${u.termsVersion ?? '-'} accepted ${formatDateTime(u.termsAcceptedAt)}'),
                _kv('Privacy Notice', '${u.privacyVersion ?? '-'} accepted ${formatDateTime(u.privacyAcceptedAt)}'),
                _kv('Email updates', u.emailNotificationsEnabled ? 'Consented ${formatDateTime(u.emailConsentedAt)}' : 'Not consented'),
              ]),
              _section('Sessions', [
                OutlinedButton.icon(onPressed: _logoutAll, icon: const Icon(Icons.logout), label: const Text('Sign out on all devices')),
              ]),
            ]),
          ),
        );
      },
    );
  }
}
