import 'package:flutter/material.dart';

import '../../auth/auth_controller.dart';
import '../widgets.dart';

/// Issues usernames and temporary passwords to verified donors and approved
/// recipients who do not have an account yet.
class AccountDistributionScreen extends StatefulWidget {
  const AccountDistributionScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AccountDistributionScreen> createState() => _AccountDistributionScreenState();
}

class _AccountDistributionScreenState extends State<AccountDistributionScreen> {
  late String _kind;
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  String? _error;

  bool get _canDonors => widget.auth.user!.can(['donors.manage']);
  bool get _canRecipients => widget.auth.user!.can(['recipients.manage']);

  @override
  void initState() {
    super.initState();
    _kind = _canDonors ? 'donor' : 'recipient';
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = _kind == 'donor'
          ? await widget.auth.api.get('/donors', query: {'verificationStatus': 'Verified', 'hasAccount': 'false', 'limit': '100'})
          : await widget.auth.api.get('/recipients', query: {'status': 'Active', 'hasAccount': 'false', 'limit': '100'});
      setState(() => _items = List<Map<String, dynamic>>.from(r.data as List));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _name(Map<String, dynamic> p) {
    if (_kind == 'donor') return p['fullName']?.toString() ?? '${p['firstName']} ${p['lastName']}';
    return p['guardianFullName']?.toString() ?? '';
  }

  String _subtitle(Map<String, dynamic> p) {
    if (_kind == 'donor') return '${p['donorCode']} · ${p['contactNumber']} · ${p['donorType']}';
    final child = (p['child'] as Map?) ?? const {};
    final guardian = (p['guardian'] as Map?) ?? const {};
    return '${p['recipientCode']} · ${guardian['contactNumber']} · Child: ${child['name']}';
  }

  Future<void> _issue(Map<String, dynamic> p) async {
    final ok = await confirmDialog(context,
        title: 'Issue account?',
        message: 'Create a MilkLink login for ${_name(p)}? The temporary password is shown only once.',
        confirm: 'Issue');
    if (!ok) return;
    try {
      final path = _kind == 'donor' ? '/donors/${p['_id']}/account' : '/recipients/${p['_id']}/account';
      final r = await widget.auth.api.post(path);
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: _name(p), credentials: Map<String, dynamic>.from(r.data as Map));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Account distribution', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text('Approved applicants waiting for their MilkLink login.'),
          const SizedBox(height: 12),
          if (_canDonors && _canRecipients)
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'donor', label: Text('Donors'), icon: Icon(Icons.volunteer_activism)),
                ButtonSegment(value: 'recipient', label: Text('Recipients'), icon: Icon(Icons.child_care)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) {
                setState(() => _kind = s.first);
                _load();
              },
            ),
          const SizedBox(height: 12),
          if (_error != null) ErrorBanner(_error!),
          if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (!_loading && _error == null && _items.isEmpty) const EmptyState('No approved applicants are waiting for an account.'),
          ..._items.map((p) => Card(
                child: ListTile(
                  title: Text(_name(p)),
                  subtitle: Text(_subtitle(p)),
                  trailing: ElevatedButton(onPressed: () => _issue(p), child: const Text('Issue')),
                ),
              )),
        ],
      ),
    );
  }
}
