import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';


/// Android first-time login (full-width phone layout): review and accept Terms and Privacy, choose optional
/// email updates, then replace the temporary password.
class MobileActivationPage extends StatefulWidget {
  const MobileActivationPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MobileActivationPage> createState() => _MobileActivationPageState();
}

class _MobileActivationPageState extends State<MobileActivationPage> {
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
          appBar: AppBar(
            title: const Text('Activate your account'),
            actions: [TextButton(onPressed: widget.auth.logout, child: const Text('Sign out', style: TextStyle(color: Colors.white)))],
          ),
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.xl),
              child: user == null
                  ? const SizedBox.shrink()
                  : _loadError != null
                      ? Column(children: [ErrorBanner(_loadError!), OutlinedButton(onPressed: _load, child: const Text('Retry'))])
                      : _versions == null
                          ? const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(child: MilkLinkAssets.logo(height: 72)),
                                const SizedBox(height: 12),
                                Text('Welcome, ${user.fullName}', style: Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 4),
                                const Text('Finish these steps before using MilkLink.'),
                                const SizedBox(height: 16),
                                if (_error != null) ErrorBanner(_error!),
                                if (_legalPending) _legalStep(context) else if (user.mustChangePassword) _passwordStep(context, user.username),
                              ],
                            ),
            ),
          ),
        );
      },
    );
  }

  Widget _document(String title, String text) {
    return Card(
      child: ExpansionTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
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
        Text('Step 1: Terms and Privacy', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _document('Terms and Conditions (${v.termsVersion})', _termsText),
        _document('Privacy Notice (${v.privacyVersion})', _privacyText),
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
        const SizedBox(height: 12),
        PrimaryButton(
          label: 'Accept and continue',
          loading: _busy,
          onPressed: _acceptTerms && _acceptPrivacy ? _acceptLegal : null,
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
          Text('Step 2: Set your own password', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const InfoBanner('Use at least 10 characters with an uppercase letter, a lowercase letter, and a number.'),
          PasswordField(
            controller: _current,
            label: 'Temporary password',
            autofillHints: const [AutofillHints.password],
            validator: (v) => Validators.required(v, 'Temporary password'),
          ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _next,
            label: 'New password',
            autofillHints: const [AutofillHints.newPassword],
            validator: (v) {
              final problems = Validators.passwordProblems(v ?? '', username: username);
              return problems.isEmpty ? null : 'Needs: ${problems.join(', ')}';
            },
          ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _confirm,
            label: 'Confirm new password',
            validator: (v) => v == _next.text ? null : 'Passwords do not match',
          ),
          const SizedBox(height: 16),
          PrimaryButton(label: 'Save password and finish', loading: _busy, onPressed: _changePassword),
        ],
      ),
    );
  }
}
