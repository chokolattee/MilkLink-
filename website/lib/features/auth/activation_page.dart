import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

/// Website first-time login: review and accept Terms and Privacy, choose
/// optional email updates, then replace the temporary password.
/// Desktop layout: branded top bar and a centred card with a step indicator.
class WebActivationPage extends StatefulWidget {
  const WebActivationPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<WebActivationPage> createState() => _WebActivationPageState();
}

class _WebActivationPageState extends State<WebActivationPage> {
  LegalVersions? _versions;
  String _termsText = '';
  String _privacyText = '';
  String? _loadError;

  bool _acceptTerms = false;
  bool _acceptPrivacy = false;
  bool _emailConsent = false;

  final _pwForm = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final versions = await widget.auth.legalVersions();
      final terms = await rootBundle.loadString('packages/milklink_shared/contracts/legal/terms.md');
      final privacy = await rootBundle.loadString('packages/milklink_shared/contracts/legal/privacy.md');
      if (!mounted) return;
      setState(() {
        _versions = versions;
        _termsText = terms;
        _privacyText = privacy;
        _emailConsent = widget.auth.user?.emailNotificationsEnabled ?? false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  bool get _legalPending {
    final u = widget.auth.user!;
    final v = _versions!;
    return u.termsVersion != v.termsVersion || u.privacyVersion != v.privacyVersion;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acceptLegal() => _run(() => widget.auth.acceptLegal(_versions!, emailConsent: _emailConsent));

  Future<void> _changePassword() async {
    if (!_pwForm.currentState!.validate()) return;
    await _run(() => widget.auth.changePassword(_current.text, _next.text));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final user = widget.auth.user;
        return Scaffold(
          backgroundColor: MilkLinkColors.background,
          body: Column(children: [
            _TopBar(onSignOut: widget.auth.logout),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Card(
                      elevation: 2,
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: user == null ? const SizedBox.shrink() : _content(context, user),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }

  Widget _content(BuildContext context, AppUser user) {
    if (_loadError != null) {
      return Column(children: [ErrorBanner(_loadError!), OutlinedButton(onPressed: _load, child: const Text('Retry'))]);
    }
    if (_versions == null) return const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
    final legal = _legalPending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Activate your account', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text('Welcome, ${user.fullName}. Finish these steps before using MilkLink.'),
        const SizedBox(height: 24),
        _Steps(current: legal ? 0 : 1),
        const SizedBox(height: 24),
        const Divider(height: 1),
        const SizedBox(height: 24),
        if (_error != null) ErrorBanner(_error!),
        if (legal) _legalStep(context) else if (user.mustChangePassword) _passwordStep(context, user.username),
      ],
    );
  }

  Widget _document(String title, String text) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md), side: BorderSide(color: Colors.grey.shade300)),
      child: ExpansionTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(child: Text(text)),
          ),
        ],
      ),
    );
  }

  Widget _legalStep(BuildContext context) {
    final v = _versions!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Terms and Privacy', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _document('Terms and Conditions (${v.termsVersion})', _termsText),
        const SizedBox(height: 8),
        _document('Privacy Notice (${v.privacyVersion})', _privacyText),
        const SizedBox(height: 12),
        CheckboxListTile(
          value: _acceptTerms,
          onChanged: (x) => setState(() => _acceptTerms = x ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I have read, understood, and agree to the MilkLink Terms and Conditions.'),
        ),
        CheckboxListTile(
          value: _acceptPrivacy,
          onChanged: (x) => setState(() => _acceptPrivacy = x ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I have read and understood the MilkLink Privacy Notice.'),
        ),
        const Divider(),
        CheckboxListTile(
          value: _emailConsent,
          onChanged: (x) => setState(() => _emailConsent = x ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('${v.emailConsentEn} (Optional)'),
          subtitle: Text(v.emailConsentTl),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _busy || !(_acceptTerms && _acceptPrivacy) ? null : _acceptLegal,
            style: FilledButton.styleFrom(minimumSize: const Size(220, 48)),
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Accept and continue'),
          ),
        ),
      ],
    );
  }

  Widget _passwordStep(BuildContext context, String username) {
    return Form(
      key: _pwForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Set your own password', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          const InfoBanner('Use at least 10 characters with an uppercase letter, a lowercase letter, and a number.'),
          PasswordField(
            controller: _current,
            label: 'Temporary password',
            autofillHints: const [AutofillHints.password],
            validator: (v) => Validators.required(v, 'Temporary password'),
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: PasswordField(
                controller: _next,
                label: 'New password',
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) {
                  final problems = Validators.passwordProblems(v ?? '', username: username);
                  return problems.isEmpty ? null : 'Needs: ${problems.join(', ')}';
                },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: PasswordField(
                controller: _confirm,
                label: 'Confirm new password',
                validator: (v) => v == _next.text ? null : 'Passwords do not match',
              ),
            ),
          ]),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _busy ? null : _changePassword,
              style: FilledButton.styleFrom(minimumSize: const Size(240, 48)),
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save password and finish'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSignOut});
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: MilkLinkColors.cardBorder)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Row(children: [
        MilkLinkAssets.logo(height: 44),
        const SizedBox(width: 12),
        Text('MilkLink', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const Spacer(),
        OutlinedButton.icon(onPressed: onSignOut, icon: const Icon(Icons.logout), label: const Text('Sign out')),
      ]),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.current});
  final int current;

  @override
  Widget build(BuildContext context) {
    const labels = ['Terms and Privacy', 'Set password'];
    return Row(children: [
      for (var i = 0; i < labels.length; i++) ...[
        if (i > 0) Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 12), color: i <= current ? MilkLinkColors.primary : Colors.grey.shade300)),
        CircleAvatar(
          radius: 14,
          backgroundColor: i < current ? MilkLinkColors.success : (i == current ? MilkLinkColors.primary : Colors.grey.shade300),
          child: i < current
              ? const Icon(Icons.check, size: 16, color: Colors.white)
              : Text('${i + 1}', style: TextStyle(fontSize: 12, color: i == current ? Colors.white : Colors.black54)),
        ),
        const SizedBox(width: 8),
        Text(labels[i], style: TextStyle(fontWeight: i == current ? FontWeight.w600 : FontWeight.w400)),
      ],
    ]);
  }
}
