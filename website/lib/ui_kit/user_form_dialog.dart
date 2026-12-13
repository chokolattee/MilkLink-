import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';


/// Create or edit a Staff/Admin account. Returns the request body.
class UserFormDialog extends StatefulWidget {
  const UserFormDialog({super.key, this.existing, required this.canCreateAdmin});
  final Map<String, dynamic>? existing;
  final bool canCreateAdmin;

  @override
  State<UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends State<UserFormDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _email;
  late final TextEditingController _contact;
  late final TextEditingController _facilities;
  late final TextEditingController _outposts;
  late String _role;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? const {};
    _name = TextEditingController(text: e['fullName']?.toString() ?? '');
    _username = TextEditingController(text: e['username']?.toString() ?? '');
    _email = TextEditingController(text: e['email']?.toString() ?? '');
    _contact = TextEditingController(text: e['contactNumber']?.toString() ?? '');
    _facilities = TextEditingController(text: ((e['facilities'] as List?) ?? const []).join(', '));
    _outposts = TextEditingController(text: ((e['outposts'] as List?) ?? const []).join(', '));
    _role = e['role']?.toString() ?? 'Staff';
  }

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _contact, _facilities, _outposts]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _split(String s) => s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final body = <String, dynamic>{
      'fullName': _name.text.trim(),
      'email': _email.text.trim(),
      'contactNumber': _contact.text.trim(),
      'role': _role,
      // Permissions are set separately with Edit Permissions (module access + actions).
      'facilities': _split(_facilities.text),
      'outposts': _split(_outposts.text),
    };
    if (!_editing && _username.text.trim().isNotEmpty) body['username'] = _username.text.trim().toLowerCase();
    Navigator.pop(context, body);
  }

  @override
  Widget build(BuildContext context) {
    final roles = ['Staff', if (widget.canCreateAdmin || _role == 'Admin') 'Admin'];
    return AlertDialog(
      title: Text(_editing ? 'Edit account' : 'New staff account'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => Validators.required(v, 'Full name')),
              const SizedBox(height: 12),
              if (!_editing) ...[
                TextFormField(
                  controller: _username,
                  decoration: const InputDecoration(labelText: 'Username (optional - generated if empty)'),
                  validator: (v) => v == null || v.trim().isEmpty || RegExp(r'^[a-z0-9._-]{4,40}$').hasMatch(v.trim().toLowerCase())
                      ? null
                      : '4-40 characters: letters, numbers, . _ -',
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(controller: _contact, decoration: const InputDecoration(labelText: 'Contact number'), validator: Validators.phone),
              const SizedBox(height: 12),
              TextFormField(controller: _email, decoration: const InputDecoration(labelText: 'Email (optional)'), validator: Validators.optionalEmail),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: roles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                onChanged: (v) => setState(() => _role = v ?? 'Staff'),
              ),
              if (!_editing) ...[
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('New accounts start with no module access. Assign permissions after creating the account.',
                      style: TextStyle(fontSize: 12)),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(controller: _facilities, decoration: const InputDecoration(labelText: 'Facilities (comma-separated)')),
              const SizedBox(height: 12),
              TextFormField(controller: _outposts, decoration: const InputDecoration(labelText: 'Outposts (comma-separated)')),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _submit, child: Text(_editing ? 'Save' : 'Create')),
      ],
    );
  }
}
