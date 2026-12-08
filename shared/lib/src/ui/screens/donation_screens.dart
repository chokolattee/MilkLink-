import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

const bloodSampleStatuses = {
  'Pending': 'Pending',
  'Collected': 'Collected',
  'Submitted': 'Submitted',
  'NotRequired': 'Not required',
};

/// One bag row in the collection form. Each bag is measured individually.
class BagEntry {
  final volume = TextEditingController();
  final label = TextEditingController();
  String? childId;

  void dispose() {
    volume.dispose();
    label.dispose();
  }

  Map<String, dynamic> toJson() => {
        'volumeMl': num.parse(volume.text.trim()),
        if (childId != null) 'childId': childId,
        if (label.text.trim().isNotEmpty) 'label': label.text.trim(),
      };
}

/// Bag volume must be a number greater than 0.
String? bagVolumeError(String? v) {
  final n = num.tryParse((v ?? '').trim());
  if (n == null) return 'Enter the measured volume';
  if (n <= 0) return 'Must be greater than 0';
  if (n > 5000) return 'Check the volume';
  return null;
}

/// Staff: records a collection with individually measured bags.
class CollectionFormScreen extends StatefulWidget {
  const CollectionFormScreen({super.key, required this.auth, this.scheduleId, this.donorId});
  final AuthController auth;
  final String? scheduleId;
  final String? donorId;

  @override
  State<CollectionFormScreen> createState() => _CollectionFormScreenState();
}

class _CollectionFormScreenState extends State<CollectionFormScreen> {
  final _form = GlobalKey<FormState>();
  // One key per form: a retried submit never creates a second donation.
  final _idempotencyKey = uuidV4();
  Map<String, dynamic>? _donor;
  DateTime _collectedAt = DateTime.now();
  String _blood = 'Pending';
  final _outpost = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();
  final List<BagEntry> _bags = [BagEntry()];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.donorId != null) _loadDonor(widget.donorId!);
  }

  Future<void> _loadDonor(String id) async {
    try {
      final r = await widget.auth.api.get('/schedules/donors', query: {'id': id});
      final list = asMaps(r.data);
      setState(() {
        if (list.isNotEmpty) {
          _donor = list.first;
        } else {
          _error = 'This donor is not currently verified and eligible.';
        }
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  @override
  void dispose() {
    for (final c in [_outpost, _location, _notes]) {
      c.dispose();
    }
    for (final b in _bags) {
      b.dispose();
    }
    super.dispose();
  }

  num get _total => _bags.fold<num>(0, (s, b) => s + (num.tryParse(b.volume.text.trim()) ?? 0));

  Future<void> _submit() async {
    if (_donor == null) {
      setState(() => _error = 'Choose the donor.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    final ok = await confirmDialog(context,
        title: 'Save collection?',
        message: '${_bags.length} bag(s), total ${formatMl(_total)}, for ${_donor!['fullName']}. Bag codes are generated on save.',
        confirm: 'Save');
    if (!ok) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String two(int n) => n.toString().padLeft(2, '0');
    final body = <String, dynamic>{
      'donorId': _donor!['_id'],
      if (widget.scheduleId != null) 'scheduleId': widget.scheduleId,
      'collectionDate': _collectedAt.toUtc().toIso8601String(),
      'collectionTime': '${two(_collectedAt.hour)}:${two(_collectedAt.minute)}',
      if (_outpost.text.trim().isNotEmpty) 'outpost': _outpost.text.trim(),
      if (_location.text.trim().isNotEmpty) 'location': _location.text.trim(),
      'bloodSampleStatus': _blood,
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      'bags': _bags.map((b) => b.toJson()).toList(),
    };
    try {
      final r = await widget.auth.api.post('/donations', headers: {'Idempotency-Key': _idempotencyKey}, body: body);
      if (!mounted) return;
      final data = Map<String, dynamic>.from(r.data as Map);
      showSnack(context, 'Donation ${data['donationCode']} recorded.');
      context.go('/app/donations/${data['_id']}');
    } on ApiException catch (e) {
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null && mounted) {
        final save = await confirmDialog(context,
            title: 'No connection',
            message: 'The collection was not sent. Save it on this device and send it automatically when the connection returns? '
                'Bag codes are generated when it syncs.',
            confirm: 'Save offline');
        if (save) {
          await queue.enqueue(
              id: _idempotencyKey,
              label: 'Collection for ${_donor!['fullName']}: ${_bags.length} bag(s), ${formatMl(_total)}',
              path: '/donations',
              body: body);
          if (!mounted) return;
          showSnack(context, 'Saved on this device. It will sync automatically.');
          context.go('/app/sync');
          return;
        }
      }
      setState(() => _error = errorText(e));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = asMaps(_donor?['children']);
    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 760,
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Record collection', style: Theme.of(context).textTheme.headlineMedium),
            if (widget.scheduleId != null) const InfoBanner('Saving marks the linked pickup schedule as Collected.'),
            if (_error != null) ErrorBanner(_error!),
            if (widget.donorId == null)
              DonorPicker(api: widget.auth.api, selected: _donor, onSelected: (d) => setState(() => _donor = d))
            else if (_donor != null)
              Card(child: ListTile(leading: const Icon(Icons.person), title: Text('${_donor!['fullName']}'), subtitle: Text('${_donor!['donorCode']}'))),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text('Collected: ${formatDateTime(_collectedAt)}'),
              trailing: const Icon(Icons.edit),
              onTap: () async {
                final w = await pickDateTime(context, initial: _collectedAt, future: false);
                if (w != null) setState(() => _collectedAt = w.isAfter(DateTime.now()) ? DateTime.now() : w);
              },
            ),
            TextFormField(controller: _outpost, maxLength: 100, decoration: const InputDecoration(labelText: 'Outpost (optional)')),
            TextFormField(controller: _location, maxLength: 200, decoration: const InputDecoration(labelText: 'Collection location (optional)')),
            DropdownButtonFormField<String>(
              initialValue: _blood,
              decoration: const InputDecoration(labelText: 'Blood sample status'),
              items: bloodSampleStatuses.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
              onChanged: (v) => setState(() => _blood = v ?? 'Pending'),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: Text('Milk bags (${_bags.length}) · total ${formatMl(_total)}', style: Theme.of(context).textTheme.titleMedium)),
              TextButton.icon(
                onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
                icon: const Icon(Icons.add),
                label: const Text('Add bag'),
              ),
            ]),
            ..._bags.asMap().entries.map((e) => _bagRow(e.key, e.value, children)),
            const SizedBox(height: 8),
            TextFormField(controller: _notes, maxLength: 2000, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
            const SizedBox(height: 8),
            PrimaryButton(label: 'Save collection', loading: _saving, onPressed: _submit),
          ]),
        ),
      ),
    );
  }

  Widget _bagRow(int i, BagEntry bag, List<Map<String, dynamic>> children) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Bag ${i + 1}'),
          SizedBox(
            width: 140,
            child: TextFormField(
              controller: bag.volume,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Volume (mL)'),
              validator: bagVolumeError,
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (children.isNotEmpty)
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String?>(
                initialValue: bag.childId,
                decoration: const InputDecoration(labelText: 'Child (optional)'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('-')),
                  ...children.map((c) => DropdownMenuItem(value: '${c['_id']}', child: Text('${c['name']}'))),
                ],
                onChanged: (v) => bag.childId = v,
              ),
            ),
          SizedBox(width: 200, child: TextFormField(controller: bag.label, maxLength: 200, decoration: const InputDecoration(labelText: 'Label (optional)', counterText: ''))),
          if (_bags.length > 1)
            IconButton(
              tooltip: 'Remove bag',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _bags.removeAt(i).dispose()),
            ),
        ]),
      ),
    );
  }
}

/// Staff: donation records.
class DonationsScreen extends StatefulWidget {
  const DonationsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<DonationsScreen> createState() => _DonationsScreenState();
}

class _DonationsScreenState extends State<DonationsScreen> {
  List<Map<String, dynamic>> _items = [];
  String? _collection;
  String? _screening;
  final _q = TextEditingController();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/donations', query: {
        'limit': '100',
        'collectionStatus': _collection,
        'screeningStatus': _screening,
        if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
      });
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _filter(String label, String? value, List<String> options, ValueChanged<String?> onChanged) => SizedBox(
        width: 200,
        child: DropdownButtonFormField<String?>(
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          items: [const DropdownMenuItem(value: null, child: Text('All')), ...options.map((o) => DropdownMenuItem(value: o, child: Text(o)))],
          onChanged: (v) {
            onChanged(v);
            _load();
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final canRecord = widget.auth.user!.can(['collection.manage']);
    return Scaffold(
      floatingActionButton: canRecord
          ? FloatingActionButton.extended(
              onPressed: () => context.go('/app/collections/new'),
              icon: const Icon(Icons.add),
              label: const Text('Record collection'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Donations', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 8, children: [
            SizedBox(
              width: 240,
              child: TextField(
                controller: _q,
                decoration: InputDecoration(labelText: 'Donation or bag code', suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _load)),
                onSubmitted: (_) => _load(),
              ),
            ),
            _filter('Collection', _collection, const ['Recorded', 'Received', 'Cancelled'], (v) => _collection = v),
            _filter('Screening', _screening, const ['Pending', 'Cleared', 'Failed'], (v) => _screening = v),
          ]),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          if (!_loading && _items.isEmpty) const EmptyState('No donations found.'),
          ..._items.map((d) {
            final donor = d['donor'] is Map ? d['donor'] as Map : const {};
            return Card(
              child: ListTile(
                title: Text('${d['donationCode']} · ${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''}'),
                subtitle: Text('${formatDate(parseDate(d['collectionDate']))} · ${d['bagCount']} bag(s) · ${formatMl(d['totalVolumeMl'])}'),
                trailing: Wrap(spacing: 4, children: [StatusBadge('${d['collectionStatus']}'), StatusBadge('Screening: ${d['screeningStatus']}')]),
                onTap: () => context.go('/app/donations/${d['_id']}'),
              ),
            );
          }),
          const SizedBox(height: 72),
        ]),
      ),
    );
  }
}

/// Staff: one donation with receive, screening and waiver actions.
class DonationDetailScreen extends StatefulWidget {
  const DonationDetailScreen({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<DonationDetailScreen> createState() => _DonationDetailScreenState();
}

class _DonationDetailScreenState extends State<DonationDetailScreen> {
  Map<String, dynamic>? _d;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/donations/${widget.id}');
      setState(() {
        _d = Map<String, dynamic>.from(r.data as Map);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive() async {
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ReceiveDialog(api: widget.auth.api));
    if (result == null) return;
    await _run(() => widget.auth.api.post('/donations/${widget.id}/receive', body: result), 'Bags received into storage.');
  }

  Future<void> _screening() async {
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _ScreeningDialog());
    if (result == null) return;
    await _run(() => widget.auth.api.patch('/donations/${widget.id}/screening', body: result), 'Screening status saved.');
  }

  Future<void> _waiver() async {
    const mimes = {'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: mimes.keys.toList());
    if (f == null) return;
    final mime = mimes[(f.extension ?? '').toLowerCase()];
    if (mime == null) {
      if (mounted) showSnack(context, 'Use a PDF, JPG, PNG or WEBP file.');
      return;
    }
    final size = f.lengthSync() ?? await f.length() ?? 0;
    if (size > 10 * 1024 * 1024) {
      if (mounted) showSnack(context, 'The file is larger than 10 MB.');
      return;
    }
    final bytes = await f.readAsBytes();
    await _run(
      () => widget.auth.api.multipart('/donations/${widget.id}/waiver',
          fields: const {}, files: [UploadFile(field: 'file', filename: f.name, bytes: bytes, mimeType: mime)]),
      'Signed waiver attached.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Center(child: _error != null ? ErrorBanner(_error!) : const CircularProgressIndicator());
    }
    final user = widget.auth.user!;
    final donor = d['donor'] is Map ? d['donor'] as Map : const {};
    final details = d['collectionDetails'] is Map ? d['collectionDetails'] as Map : const {};
    final childNames = {for (final c in asMaps(donor['children'])) '${c['_id']}': '${c['name']}'};
    final recorded = d['collectionStatus'] == 'Recorded';
    final screeningPending = d['screeningStatus'] == 'Pending';

    Widget row(String k, Object? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 170, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: Text(v == null || '$v'.isEmpty ? '-' : '$v')),
          ]),
        );

    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 900,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/app/donations')),
            Expanded(child: Text('${d['donationCode']}', style: Theme.of(context).textTheme.headlineMedium)),
          ]),
          Wrap(spacing: 8, children: [StatusBadge('${d['collectionStatus']}'), StatusBadge('Screening: ${d['screeningStatus']}')]),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          row('Donor', '${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''} (${donor['donorCode'] ?? ''})'),
          row('Collected', '${formatDate(parseDate(d['collectionDate']))} ${d['collectionTime'] ?? ''}'),
          row('Outpost', d['collectionOutpost']),
          row('Location', details['location']),
          row('Blood sample', bloodSampleStatuses[details['bloodSampleStatus']] ?? details['bloodSampleStatus']),
          row('Recorded by', details['recordedBy'] is Map ? details['recordedBy']['fullName'] : null),
          row('Notes', details['notes']),
          row('Signed waiver', details['signedWaiver'] != null ? 'Attached' : 'Not attached'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (recorded && user.can(['storage.manage']))
              ElevatedButton.icon(onPressed: _busy ? null : _receive, icon: const Icon(Icons.kitchen), label: const Text('Receive into storage')),
            if (screeningPending && user.can(['laboratory.manage', 'donors.manage']))
              OutlinedButton.icon(onPressed: _busy ? null : _screening, icon: const Icon(Icons.verified_outlined), label: const Text('Record screening')),
            if (details['signedWaiver'] == null && user.can(['collection.manage']))
              OutlinedButton.icon(onPressed: _busy ? null : _waiver, icon: const Icon(Icons.upload_file), label: const Text('Attach signed waiver')),
          ]),
          const SizedBox(height: 16),
          Text('Bags (${d['bagCount']}) · ${formatMl(d['totalVolumeMl'])}', style: Theme.of(context).textTheme.titleLarge),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Bag code')),
                DataColumn(label: Text('Volume'), numeric: true),
                DataColumn(label: Text('Collected')),
                DataColumn(label: Text('Child')),
                DataColumn(label: Text('Label')),
              ],
              rows: asMaps(d['bags'])
                  .map((b) => DataRow(cells: [
                        DataCell(Text('${b['bagCode']}')),
                        DataCell(Text(formatMl(b['volumeMl']))),
                        DataCell(Text(formatDate(parseDate(b['collectionDate'])))),
                        DataCell(Text(childNames['${b['childId']}'] ?? '-')),
                        DataCell(Text('${b['label'] ?? '-'}')),
                      ]))
                  .toList(),
            ),
          ),
          const SizedBox(height: 16),
          Text('History', style: Theme.of(context).textTheme.titleLarge),
          ...asMaps(d['statusHistory']).map((h) => ListTile(
                dense: true,
                title: Text('${h['from'] ?? ''} → ${h['to']}'.trim()),
                subtitle: Text([formatDateTime(parseDate(h['at'])), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · ')),
              )),
        ]),
      ),
    );
  }
}

class _ReceiveDialog extends StatefulWidget {
  const _ReceiveDialog({required this.api});
  final ApiClient api;

  @override
  State<_ReceiveDialog> createState() => _ReceiveDialogState();
}

class _ReceiveDialogState extends State<_ReceiveDialog> {
  List<Map<String, dynamic>> _units = [];
  String? _unitId;
  final _remarks = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units').then((r) {
      if (mounted) setState(() => _units = asMaps(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Units meant for pending screening are listed first.
    final sorted = [..._units]..sort((a, b) => (a['purpose'] == 'PendingScreening' ? 0 : 1).compareTo(b['purpose'] == 'PendingScreening' ? 0 : 1));
    return AlertDialog(
      scrollable: true,
      title: const Text('Receive into storage'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const InfoBanner('Each bag becomes an inventory record with status Pending Screening.'),
          if (_error != null) ErrorBanner(_error!),
          DropdownButtonFormField<String>(
            initialValue: _unitId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Storage unit'),
            items: sorted
                .map((u) => DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} · ${u['name']} (${u['facility']}, ${u['purpose']})')))
                .toList(),
            onChanged: (v) => setState(() => _unitId = v),
          ),
          TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _unitId == null
              ? null
              : () => Navigator.pop(context, {
                    'storageUnitId': _unitId,
                    if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
                  }),
          child: const Text('Receive'),
        ),
      ],
    );
  }
}

class _ScreeningDialog extends StatefulWidget {
  const _ScreeningDialog();

  @override
  State<_ScreeningDialog> createState() => _ScreeningDialogState();
}

class _ScreeningDialogState extends State<_ScreeningDialog> {
  String? _status;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _status != null && _notes.text.trim().isNotEmpty;
    return AlertDialog(
      scrollable: true,
      title: const Text('Record screening decision'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const InfoBanner('Record the decision made under the milk bank\'s official screening protocol. Failed moves stored bags to Quarantine and cannot be reversed here.'),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'Cleared', label: Text('Cleared'), icon: Icon(Icons.check)),
              ButtonSegment(value: 'Failed', label: Text('Failed'), icon: Icon(Icons.block)),
            ],
            selected: {if (_status != null) _status!},
            onSelectionChanged: (s) => setState(() => _status = s.isEmpty ? null : s.first),
          ),
          TextField(
            controller: _notes,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes (required)'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: valid ? () => Navigator.pop(context, {'screeningStatus': _status, 'notes': _notes.text.trim()}) : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
