import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';


InputDecoration _roundedDecoration(String label, IconData icon) => InputDecoration(
      hintText: label,
      prefixIcon: Icon(icon, color: Colors.grey.shade600),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: MilkLinkColors.primary, width: 1.5)),
    );

/// Centered split-panel modal overlay for staff/user login on the website.
class LoginDialog extends StatelessWidget {
  const LoginDialog({super.key, required this.auth, this.onApplyDonor, this.onApplyRecipient});
  final AuthController auth;
  final VoidCallback? onApplyDonor;
  final VoidCallback? onApplyRecipient;

  static Future<void> show(
    BuildContext context,
    AuthController auth, {
    VoidCallback? onApplyDonor,
    VoidCallback? onApplyRecipient,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black54,
      builder: (_) => LoginDialog(
        auth: auth,
        onApplyDonor: onApplyDonor,
        onApplyRecipient: onApplyRecipient,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880, maxHeight: 560),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 660;
            if (!isWide) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 180, child: _BrandPanel()),
                    _WebLoginPanel(auth: auth),
                  ],
                ),
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _BrandPanel()),
                Expanded(child: _WebLoginPanel(auth: auth)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image(image: MilkLinkAssets.photo(), fit: BoxFit.cover),
        Container(color: const Color(0xFF0A3D7A).withValues(alpha: 0.78)),
        const Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'MilkLink',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Colors.white),
              ),
              SizedBox(height: 10),
              Text(
                'Pasig City Human Milk Bank.\nEvery drop gives a newborn a chance.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.5, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WebLoginPanel extends StatefulWidget {
  const _WebLoginPanel({required this.auth});
  final AuthController auth;

  @override
  State<_WebLoginPanel> createState() => _WebLoginPanelState();
}

class _WebLoginPanelState extends State<_WebLoginPanel> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _notice = widget.auth.takeNotice();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.login(_username.text, _password.text);
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 16, 32, 28),
        child: AutofillGroup(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                Center(child: MilkLinkAssets.logo(height: 64)),
                const SizedBox(height: 12),
                const Text(
                  'Welcome',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: MilkLinkColors.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Login with username or email',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 24),
                if (_notice != null) InfoBanner(_notice!),
                if (_error != null) ErrorBanner(_error!),
                TextFormField(
                  controller: _username,
                  decoration: _roundedDecoration('Username or email', Icons.person_outline).copyWith(
                    labelText: 'Username or email',
                    hintText: null,
                  ),
                  autofillHints: const [AutofillHints.username],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  validator: (v) => Validators.required(v, 'Username or email'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: _roundedDecoration('Password', Icons.lock_outline).copyWith(
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  validator: (v) => Validators.required(v, 'Password'),
                ),
                const SizedBox(height: 22),
                Center(
                  child: SizedBox(
                    width: 180,
                    height: 44,
                    child: ElevatedButton(
                      onPressed: _busy ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: MilkLinkColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: _busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('LOGIN', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
