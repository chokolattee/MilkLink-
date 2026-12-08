import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../design/tokens.dart';
import '../theme/milklink_colors.dart';

/// Shared client-side checks. The backend repeats every one of them.
class Validators {
  Validators._();

  static String? required(String? v, [String label = 'This field']) =>
      (v == null || v.trim().isEmpty) ? '$label is required' : null;

  static String? phone(String? v) {
    if (v == null || v.trim().isEmpty) return 'Contact number is required';
    final s = v.replaceAll(RegExp(r'[\s()-]'), '');
    return RegExp(r'^(\+63|0)\d{9,10}$').hasMatch(s) ? null : 'Enter a valid Philippine contact number';
  }

  /// Email is optional: empty passes, anything else must look like an address.
  static String? optionalEmail(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(v.trim()) ? null : 'Enter a valid email address';
  }

  /// Same rules as backend utils/passwords.js.
  static List<String> passwordProblems(String password, {String? username}) {
    final p = <String>[];
    if (password.length < 10) p.add('at least 10 characters');
    if (password.length > 128) p.add('at most 128 characters');
    if (!RegExp('[a-z]').hasMatch(password)) p.add('a lowercase letter');
    if (!RegExp('[A-Z]').hasMatch(password)) p.add('an uppercase letter');
    if (!RegExp(r'\d').hasMatch(password)) p.add('a number');
    if (username != null && username.isNotEmpty && password.toLowerCase().contains(username.toLowerCase())) {
      p.add('must not contain your username');
    }
    return p;
  }
}

/// Centers content with a readable max width on large screens.
class ResponsiveCenter extends StatelessWidget {
  const ResponsiveCenter({super.key, required this.child, this.maxWidth = 560, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final double maxWidth;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: MilkLinkColors.error.withValues(alpha: 0.08),
        border: Border.all(color: MilkLinkColors.error.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: MilkLinkColors.error),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(color: MilkLinkColors.error))),
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  const InfoBanner(this.message, {super.key, this.color = MilkLinkColors.primary, this.icon = Icons.info_outline});
  final String message;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

/// Full-width button showing a spinner while [loading].
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.loading = false});
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(label),
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label, this.validator, this.autofillHints});
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final Iterable<String>? autofillHints;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _hidden,
      autofillHints: widget.autofillHints,
      validator: widget.validator,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Show password' : 'Hide password',
          icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.label, {super.key});
  final String label;

  // Colour rules live in the shared design tokens so both platforms agree.
  Color get _color => toneColor(statusTone(label));

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: _color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
      child: Text(statusLabel(label), style: TextStyle(color: _color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.icon = Icons.inbox_outlined});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(icon, size: 48, color: MilkLinkColors.text.withValues(alpha: 0.4)),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Readable message for any error thrown by API calls.
String errorText(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

Future<bool> confirmDialog(BuildContext context, {required String title, required String message, String confirm = 'Confirm'}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirm)),
      ],
    ),
  );
  return result == true;
}

/// Shows issued credentials once. They are never retrievable again.
Future<void> showCredentialsDialog(BuildContext context, {required String fullName, required Map<String, dynamic> credentials}) {
  final username = credentials['username']?.toString() ?? '';
  final password = credentials['temporaryPassword']?.toString() ?? '';
  final expires = DateTime.tryParse(credentials['expiresAt']?.toString() ?? '')?.toLocal();

  Widget row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 120, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: SelectableText(value, style: const TextStyle(fontFamily: 'monospace', fontSize: 16))),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () => Clipboard.setData(ClipboardData(text: value)),
            ),
          ],
        ),
      );

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: const Text('Account credentials'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InfoBanner(
              'Shown only once. Give these to the person privately. They must change the password at first login.',
              color: MilkLinkColors.warning,
              icon: Icons.warning_amber,
            ),
            row('Name', fullName),
            row('Username', username),
            row('Temporary password', password),
            if (expires != null) row('Expires', '${expires.year}-${_two(expires.month)}-${_two(expires.day)} ${_two(expires.hour)}:${_two(expires.minute)}'),
          ],
        ),
      ),
      actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('I have recorded these'))],
    ),
  );
}

String _two(int n) => n.toString().padLeft(2, '0');

String formatDateTime(DateTime? d) =>
    d == null ? '-' : '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

const permissionLabels = <String, String>{
  'donors.manage': 'Donor records & applications',
  'recipients.manage': 'Recipient records & applications',
  'requests.manage': 'Milk requests',
  'collection.manage': 'Collection',
  'storage.manage': 'Storage',
  'laboratory.manage': 'Laboratory',
  'pasteurization.manage': 'Pasteurization',
  'inventory.manage': 'Inventory',
  'delivery.manage': 'Delivery',
};
