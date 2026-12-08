import 'package:flutter/material.dart';

import '../../auth/auth_controller.dart';
import '../widgets.dart';

/// Admin-only: staff and administrator accounts.
class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final _search = TextEditingController();
  String? _role;
  final List<Map<String, dynamic>> _users = [];
  int _page = 1;
  int _pages = 1;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _users.clear();
    _page = 1;
    await _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/users', query: {
        'page': '$_page',
        'limit': '20',
        'q': _search.text.trim(),
        'role': _role,
      });
      setState(() {
        _users.addAll(List<Map<String, dynamic>>.from(r.data as List));
        _pages = (r.meta?['pages'] as num?)?.toInt() ?? 1;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _canManage(Map<String, dynamic> u) {
    final me = widget.auth.user!;
    if (u['_id'] == me.id || u['role'] == 'SuperAdmin') return false;
    if (u['role'] == 'Admin') return me.isSuperAdmin;
    return true;
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<void> _create() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => UserFormDialog(canCreateAdmin: widget.auth.user!.isSuperAdmin));
    if (body == null) return;
    await _act(() async {
      final r = await widget.auth.api.post('/users', body: body);
      final data = r.data as Map<String, dynamic>;
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: data['user']['fullName'].toString(), credentials: Map<String, dynamic>.from(data['credentials'] as Map));
      await _reload();
    });
  }

  Future<void> _edit(Map<String, dynamic> u) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => UserFormDialog(existing: u, canCreateAdmin: widget.auth.user!.isSuperAdmin),
    );
    if (body == null) return;
    await _act(() async {
      await widget.auth.api.patch('/users/${u['_id']}', body: body);
      await _reload();
    });
  }

  Future<void> _toggleStatus(Map<String, dynamic> u) async {
    final deactivate = u['accountStatus'] != 'Deactivated';
    final ok = await confirmDialog(context,
        title: deactivate ? 'Deactivate account?' : 'Reactivate account?',
        message: deactivate ? '${u['fullName']} will be signed out and cannot log in.' : '${u['fullName']} will be able to log in again.',
        confirm: deactivate ? 'Deactivate' : 'Reactivate');
    if (!ok) return;
    await _act(() async {
      await widget.auth.api.patch('/users/${u['_id']}/status', body: {'status': deactivate ? 'Deactivated' : 'Active'});
      await _reload();
    });
  }

  Future<void> _resetPassword(Map<String, dynamic> u) async {
    final ok = await confirmDialog(context,
        title: 'Reset password?', message: 'A new temporary password is issued and ${u['fullName']} is signed out everywhere.', confirm: 'Reset');
    if (!ok) return;
    await _act(() async {
      final r = await widget.auth.api.post('/users/${u['_id']}/reset-password');
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: u['fullName'].toString(), credentials: Map<String, dynamic>.from(r.data as Map));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.person_add), label: const Text('New staff')),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Text('Users', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(labelText: 'Search name or username', prefixIcon: Icon(Icons.search)),
                  onSubmitted: (_) => _reload(),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String?>(
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const [null, 'Staff', 'Admin', 'SuperAdmin', 'Donor', 'Recipient']
                      .map((r) => DropdownMenuItem(value: r, child: Text(r ?? 'All roles')))
                      .toList(),
                  onChanged: (v) {
                    _role = v;
                    _reload();
                  },
                ),
              ),
            ]),
            const SizedBox(height: 16),
            if (_error != null) ErrorBanner(_error!),
            if (!_loading && _users.isEmpty && _error == null) const EmptyState('No users found.'),
            ..._users.map((u) => Card(
                  child: ListTile(
                    title: Text(u['fullName'].toString()),
                    subtitle: Text('${u['username']} · ${u['role']}'
                        '${(u['permissions'] as List?)?.isNotEmpty == true ? '\n${(u['permissions'] as List).map((p) => permissionLabels[p] ?? p).join(', ')}' : ''}'),
                    isThreeLine: (u['permissions'] as List?)?.isNotEmpty == true,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      StatusBadge(u['accountStatus'].toString()),
                      if (_canManage(u))
                        PopupMenuButton<String>(
                          onSelected: (a) {
                            if (a == 'edit') _edit(u);
                            if (a == 'status') _toggleStatus(u);
                            if (a == 'reset') _resetPassword(u);
                          },
                          itemBuilder: (_) => [
                            if (u['role'] == 'Staff' || u['role'] == 'Admin') const PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(value: 'status', child: Text(u['accountStatus'] == 'Deactivated' ? 'Reactivate' : 'Deactivate')),
                            const PopupMenuItem(value: 'reset', child: Text('Reset password')),
                          ],
                        ),
                    ]),
                  ),
                )),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (!_loading && _page < _pages)
              TextButton(
                onPressed: () {
                  _page += 1;
                  _fetch();
                },
                child: const Text('Load more'),
              ),
          ],
        ),
      ),
    );
  }
}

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
  late Set<String> _permissions;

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
    _permissions = Set<String>.from((e['permissions'] as List?) ?? const []);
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
      'permissions': _role == 'Staff' ? _permissions.toList() : <String>[],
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
              if (_role == 'Staff') ...[
                const SizedBox(height: 12),
                const Align(alignment: Alignment.centerLeft, child: Text('Permissions', style: TextStyle(fontWeight: FontWeight.w600))),
                ...permissionLabels.entries.map((p) => CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _permissions.contains(p.key),
                      title: Text(p.value),
                      onChanged: (on) => setState(() => on == true ? _permissions.add(p.key) : _permissions.remove(p.key)),
                    )),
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
