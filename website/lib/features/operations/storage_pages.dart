import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import '../../components/section_tabs.dart';

String _storageLabel(dynamic s) => storageStatusLabels['$s'] ?? '$s';

String _donorName(dynamic d) {
  final m = mapOf(d);
  if (m.isEmpty) return '—';
  return '${m['firstName'] ?? ''} ${m['lastName'] ?? ''}'.trim();
}

/// "12 Jan – 15 Jan" from the earliest and latest bag expression dates.
String _dateRange(dynamic from, dynamic to) {
  final a = day(from), b = day(to);
  if (a.isEmpty || a == '—') return '—';
  return a == b ? a : '$a – $b';
}

(dynamic, dynamic) _bagDates(List<Map<String, dynamic>> bags) {
  final dates = [for (final b in bags) if (b['collectionDate'] != null) '${b['collectionDate']}']..sort();
  return dates.isEmpty ? (null, null) : (dates.first, dates.last);
}

num _bagTotal(List<Map<String, dynamic>> bags) => bags.fold<num>(0, (s, b) => s + ((b['volumeMl'] as num?) ?? 0));

/// Inventory and storage: receive collected milk into an Unpasteurized fridge,
/// see what is stored, and manage the fridges. Pasteurization stays in Batches.
class StoragePage extends StatefulWidget {
  const StoragePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  List<Map<String, dynamic>> _summary = [];

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    try {
      final s = asMaps((await _api.get('/inventory/summary')).data);
      if (mounted) setState(() => _summary = s);
    } catch (_) {
      // The summary needs storage, inventory or laboratory permission; the tables still work.
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    final canReceive = user.can(['storage.manage']);
    return PortalPage(
      title: 'Inventory and Storage',
      subtitle: 'Receive collected milk into an Unpasteurized fridge and track what each fridge holds. '
          'Capacity is computed from stored inventory.',
      children: [
        if (_summary.isNotEmpty) ...[
          KpiGrid(minCardWidth: 200, cards: [
            for (final s in _summary)
              KpiCard(label: _storageLabel(s['_id']), value: '${s['count']}', caption: ml(s['volumeMl']), icon: Icons.kitchen_outlined),
          ]),
          gap,
        ],
        SectionTabs(tabs: [
          if (canReceive) ('Receive collected milk', () => _ReceiveTab(api: _api, onReceived: _loadSummary)),
          ('Unpasteurized inventory', () => _StoredTab(api: _api)),
          ('Pasteurized inventory', () => _PasteurizedTab(api: _api)),
          ('Fridges', () => FridgeTable(auth: widget.auth)),
        ]),
      ],
    );
  }
}

// ============================================================ receive

/// Donations in Collected status (collectionStatus Recorded) that are not yet stored.
class _ReceiveTab extends StatefulWidget {
  const _ReceiveTab({required this.api, required this.onReceived});
  final ApiClient api;
  final Future<void> Function() onReceived;

  @override
  State<_ReceiveTab> createState() => _ReceiveTabState();
}

class _ReceiveTabState extends State<_ReceiveTab> {
  late final PagedQuery _q = PagedQuery(
    api: widget.api,
    path: '/donations',
    sortKey: 'collectionDate',
    filters: {'collectionStatus': 'Recorded'},
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _receive(RecordRow d) async {
    final done = await receiveCollection(context, widget.api, Map<String, dynamic>.from(d));
    if (done) {
      await _q.load();
      await widget.onReceived();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const InfoBanner('Collections that reached Collected status and are not yet stored. '
          'The whole collection goes into one active Unpasteurized fridge.'),
      gap,
      FilterToolbar(query: _q, searchHint: 'Donation or bag code', filters: const []),
      PortalTable(
        query: _q,
        emptyMessage: 'No collected milk is waiting to be stored.',
        onRowTap: _receive,
        columns: [
          TableCol.field('Collection', 'donationCode', sortKey: 'donationCode'),
          TableCol('Donor', (r) => Text(_donorName(r['donor']), overflow: TextOverflow.ellipsis), flex: 2, text: (r) => _donorName(r['donor'])),
          TableCol('Donation type', (r) => Text('${mapOf(r['donor'])['donorType'] ?? '—'}'), text: (r) => '${mapOf(r['donor'])['donorType'] ?? ''}'),
          TableCol('Bags', (r) => Text('${r['bagCount'] ?? 0}'), sortKey: 'bagCount', numeric: true, text: (r) => '${r['bagCount'] ?? 0}'),
          TableCol('Total', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
          TableCol('Expressed', (r) {
            final (a, b) = _bagDates(asMaps(r['bags']));
            return Text(_dateRange(a, b));
          }, flex: 2, text: (r) {
            final (a, b) = _bagDates(asMaps(r['bags']));
            return _dateRange(a, b);
          }),
          TableCol('Collected', (r) => Text(day(r['collectionDate'])), sortKey: 'collectionDate', text: (r) => day(r['collectionDate'])),
          TableCol('Collection', (r) => const Align(alignment: Alignment.centerLeft, child: StatusBadge('Collected')), text: (_) => 'Collected'),
        ],
        rowActions: [RowAction('Receive into storage', Icons.kitchen, _receive)],
      ),
    ]);
  }
}

/// Opens the receiving dialog for one collected donation. True when it was stored.
/// Used by the storage page and the donation detail page, so receiving has one implementation.
Future<bool> receiveCollection(BuildContext context, ApiClient api, Map<String, dynamic> donation) async {
  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReceiveCollectionDialog(api: api, donation: donation),
  );
  if (result == null || !context.mounted) return false;
  final made = asMaps(mapOf(result['autoBatch'])['batches']);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(made.isEmpty
        ? '${donation['donationCode']} stored.'
        : '${donation['donationCode']} stored. Draft batch ${made.map((b) => b['batchNumber']).join(', ')} created.'),
    action: made.isEmpty
        ? null
        : SnackBarAction(
            label: 'Open batch',
            onPressed: () => milkLinkGo(context, '${Modules.batches.path}/${made.first['_id'] ?? made.first['id']}'),
          ),
  ));
  return true;
}

/// Pick an active Unpasteurized fridge with room for the whole collection, then
/// receive. The server repeats every check; the button is locked while saving.
class ReceiveCollectionDialog extends StatefulWidget {
  const ReceiveCollectionDialog({super.key, required this.api, required this.donation});
  final ApiClient api;
  final Map<String, dynamic> donation;

  @override
  State<ReceiveCollectionDialog> createState() => _ReceiveCollectionDialogState();
}

class _ReceiveCollectionDialogState extends State<ReceiveCollectionDialog> {
  List<Map<String, dynamic>>? _units;
  String? _unitId;
  final _remarks = TextEditingController();
  String? _error;
  bool _saving = false;

  List<Map<String, dynamic>> get _bags => asMaps(widget.donation['bags']);
  num get _total => _bagTotal(_bags);

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units', query: {'storageType': 'Unpasteurized'}).then((r) {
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

  String? _blocked(Map<String, dynamic> u) {
    if (u['capacityMl'] == null) return 'No maximum capacity set';
    if (((u['remainingMl'] as num?) ?? 0) < _total) return 'Not enough room';
    return null;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await widget.api.post('/donations/${widget.donation['_id'] ?? widget.donation['id']}/receive', body: {
        'storageUnitId': _unitId,
        if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
      });
      if (mounted) Navigator.pop(context, mapOf(r.data));
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.donation;
    final (from, to) = _bagDates(_bags);
    final units = _units;
    return AlertDialog(
      scrollable: true,
      title: Text('Receive ${d['donationCode']} into storage'),
      content: SizedBox(
        width: 640,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (d['screeningStatus'] == 'Cleared')
            const InfoBanner('Screening is already cleared: after receiving, the bags go to the pasteurization freezer '
                'and into a Draft batch. A link to the batch appears after you save.'),
          FieldList([
            ('Donor', _donorName(d['donor'])),
            ('Donation type', mapOf(d['donor'])['donorType']?.toString()),
            ('Bags', '${_bags.length}'),
            ('Total volume', ml(_total)),
            ('Expressed', _dateRange(from, to)),
          ], minColumnWidth: 180),
          for (final b in _bags)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.water_drop_outlined),
              title: Text('${b['bagCode']}'),
              subtitle: Text('Expressed ${day(b['collectionDate'])}'),
              trailing: Text(ml(b['volumeMl'])),
            ),
          const Divider(),
          Text('Unpasteurized fridge', style: Theme.of(context).textTheme.titleSmall),
          if (_error != null) ErrorBanner(_error!),
          if (units == null && _error == null) const LinearProgressIndicator(),
          if (units != null && units.isEmpty)
            const InfoBanner('No active fridge exists. An admin must first add one under Fridges '
                '(status Active, with a capacity limit).'),
          if (units != null)
            for (final u in units)
              () {
                final blocked = _blocked(u);
                final id = '${u['_id']}';
                return ListTile(
                  enabled: blocked == null && !_saving,
                  selected: _unitId == id,
                  leading: Icon(_unitId == id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  onTap: () => setState(() => _unitId = id),
                  contentPadding: EdgeInsets.zero,
                  title: Text('${u['name']} · ${u['code']}'),
                  subtitle: Text([
                    [u['facility'], u['location']].where((x) => x != null && '$x'.isNotEmpty).join(' / '),
                    'Max ${u['capacityMl'] == null ? '—' : ml(u['capacityMl'])} · Occupied ${ml(u['occupiedMl'])} · '
                        'Remaining ${u['remainingMl'] == null ? '—' : ml(u['remainingMl'])}',
                    if (blocked != null) blocked,
                  ].join('\n')),
                  isThreeLine: true,
                );
              }(),
          TextField(controller: _remarks, enabled: !_saving, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
          const Text('Receiving is recorded under your account with the current date and time. '
              'Expiration is set 14 days after the earliest expression date.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _unitId == null || _saving ? null : _save,
          child: Text(_saving ? 'Receiving…' : 'Receive'),
        ),
      ],
    );
  }
}

// ============================================================ stored inventory

/// Stored milk per received collection (raw-bag inventory grouped by donation).
class _StoredTab extends StatefulWidget {
  const _StoredTab({required this.api});
  final ApiClient api;

  @override
  State<_StoredTab> createState() => _StoredTabState();
}

class _StoredTabState extends State<_StoredTab> {
  late final LocalQuery _q = LocalQuery(
    api: widget.api,
    path: '/inventory/collections',
    searchKeys: const ['donation.donationCode', 'donor.donorCode', 'donor.firstName', 'donor.lastName'],
    sortKey: 'receivedAt',
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _units(RecordRow r) => [for (final u in asMaps(r['storageUnits'])) u['name'] == null ? '${u['code']}' : '${u['name']} · ${u['code']}'].join(', ');
  String _statuses(RecordRow r) => [for (final s in (r['statuses'] as List? ?? const [])) _storageLabel(s)].join(', ');

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterToolbar(query: _q, searchHint: 'Collection code or donor', filters: const []),
      PortalTable(
        query: _q,
        emptyMessage: 'No milk has been received into storage yet.',
        onRowTap: (r) => milkLinkGo(context, '${Modules.donations.path}/${mapOf(r['donation'])['_id']}'),
        columns: [
          TableCol('Inventory', (r) => Text('INV-${mapOf(r['donation'])['donationCode']}'), text: (r) => 'INV-${mapOf(r['donation'])['donationCode']}'),
          TableCol('Donor', (r) => Text(_donorName(r['donor']), overflow: TextOverflow.ellipsis), flex: 2, text: (r) => _donorName(r['donor'])),
          TableCol('Collection', (r) => Text('${mapOf(r['donation'])['donationCode']}'), sortKey: 'donation.donationCode', text: (r) => '${mapOf(r['donation'])['donationCode']}'),
          TableCol('Donation type', (r) => Text('${mapOf(r['donor'])['donorType'] ?? '—'}'), text: (r) => '${mapOf(r['donor'])['donorType'] ?? ''}'),
          TableCol('Bags', (r) => Text('${r['bagCount']}'), sortKey: 'bagCount', numeric: true, text: (r) => '${r['bagCount']}'),
          TableCol('Volume', (r) => Text(ml(r['currentVolumeMl'])), sortKey: 'currentVolumeMl', numeric: true, text: (r) => ml(r['currentVolumeMl'])),
          TableCol('Fridge', (r) => Text(_units(r), overflow: TextOverflow.ellipsis), flex: 2, text: _units),
          TableCol('Expressed', (r) => Text(_dateRange(r['expressedFrom'], r['expressedTo'])), flex: 2,
              text: (r) => _dateRange(r['expressedFrom'], r['expressedTo'])),
          TableCol('Expires', (r) => Text(day(r['expirationDate'])), sortKey: 'expirationDate', text: (r) => day(r['expirationDate'])),
          TableCol('Status', (r) => Text(_statuses(r), overflow: TextOverflow.ellipsis), flex: 2, text: _statuses),
          TableCol('Received', (r) => Text(day(r['receivedAt'])), sortKey: 'receivedAt', text: (r) => day(r['receivedAt'])),
          TableCol('Received by', (r) => Text('${mapOf(r['receivedBy'])['fullName'] ?? '—'}'), flex: 2,
              text: (r) => '${mapOf(r['receivedBy'])['fullName'] ?? ''}'),
        ],
      ),
    ]);
  }
}

// ============================================================ pasteurized inventory

/// Pasteurized bottles, each traceable to its batch (and through the batch to
/// its source donations). Processing itself stays in Milk Batches.
class _PasteurizedTab extends StatefulWidget {
  const _PasteurizedTab({required this.api});
  final ApiClient api;

  @override
  State<_PasteurizedTab> createState() => _PasteurizedTabState();
}

class _PasteurizedTabState extends State<_PasteurizedTab> {
  late final PagedQuery _q = PagedQuery(
    api: widget.api,
    path: '/inventory',
    sortKey: 'storageDate',
    fixed: const {'unitType': 'Bottle'},
  )..load();

  static const _bottleStatuses = ['PasteurizedStorage', 'PendingApproval', 'Released', 'Reserved', 'Dispensed', 'Expired', 'Disposed'];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterToolbar(
        query: _q,
        searchHint: 'Bottle code',
        filters: [FilterOption('status', 'Status', _bottleStatuses, labels: {for (final s in _bottleStatuses) s: _storageLabel(s)})],
      ),
      PortalTable(
        query: _q,
        emptyMessage: 'No pasteurized bottles yet. Bottles appear here after a batch is cooled.',
        onRowTap: (r) {
          final b = mapOf(r['batch']);
          if (b.isNotEmpty) milkLinkGo(context, '${Modules.batches.path}/${b['_id'] ?? b['id']}');
        },
        columns: [
          TableCol.field('Bottle', 'inventoryCode', sortKey: 'inventoryCode'),
          TableCol('Batch', (r) => Text('${mapOf(r['batch'])['batchNumber'] ?? '—'}'), text: (r) => '${mapOf(r['batch'])['batchNumber'] ?? ''}'),
          TableCol('Fridge', (r) => Text('${r['facility'] ?? ''} / ${r['storageUnit'] ?? '—'}', overflow: TextOverflow.ellipsis),
              sortKey: 'storageUnit', flex: 2, text: (r) => '${r['facility'] ?? ''} / ${r['storageUnit'] ?? ''}'),
          TableCol('Volume', (r) => Text(ml(r['currentVolumeMl'])), sortKey: 'currentVolumeMl', numeric: true, text: (r) => ml(r['currentVolumeMl'])),
          TableCol('Stored', (r) => Text(day(r['storageDate'])), sortKey: 'storageDate', text: (r) => day(r['storageDate'])),
          TableCol('Expires', (r) => Text(day(r['expirationDate'])), sortKey: 'expirationDate', text: (r) => day(r['expirationDate'])),
          TableCol('Status', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(_storageLabel(r['status']))), sortKey: 'status',
              text: (r) => _storageLabel(r['status'])),
        ],
      ),
    ]);
  }
}

// ============================================================ storage units

/// Admin: freezers and refrigerators (the Fridges tab, on its own page).
class StorageUnitsPage extends StatelessWidget {
  const StorageUnitsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Storage Facilities',
      subtitle: 'Storage temperatures follow the official milk bank protocol. MilkLink does not set them.',
      children: [FridgeTable(auth: auth)],
    );
  }
}

/// Fridges with capacity computed from stored inventory. Admins create, edit and
/// activate or deactivate them; units are never deleted. Staff view only.
class FridgeTable extends StatefulWidget {
  const FridgeTable({super.key, required this.auth});
  final AuthController auth;

  @override
  State<FridgeTable> createState() => _FridgeTableState();
}

class _FridgeTableState extends State<FridgeTable> {
  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/storage-units',
    params: const {'active': 'all'},
    searchKeys: const ['code', 'name', 'facility', 'location'],
    sortKey: 'code',
    ascending: true,
  )..load();

  bool get _admin => widget.auth.user!.canDo('storage', 'edit');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _send(RecordRow? unit, Map<String, dynamic> body) async {
    if (unit == null) {
      await widget.auth.api.post('/storage-units', body: body);
    } else {
      await widget.auth.api.patch('/storage-units/${unit['_id']}', body: body);
    }
  }

  Future<void> _save(RecordRow? unit, Map<String, dynamic> body, String done) async {
    try {
      await _send(unit, body);
      if (mounted) showSnack(context, done);
      await _q.refresh();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  /// Opens the fridge form. The dialog saves itself so a rejected save (for example
  /// a capacity below what the fridge already holds) is shown inside the form.
  Future<void> _edit([RecordRow? unit]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _UnitDialog(unit: unit, onSave: (body) => _send(unit, body)),
    );
    if (saved != true) return;
    if (mounted) showSnack(context, unit == null ? 'Fridge created.' : 'Fridge saved.');
    await _q.refresh();
  }

  Future<void> _toggle(RecordRow unit) async {
    final on = unit['active'] == true;
    final ok = await confirmDialog(context,
        title: on ? 'Deactivate ${unit['name']}?' : 'Activate ${unit['name']}?',
        message: on ? 'Milk can no longer be received into this fridge. Stored milk stays recorded.' : 'Milk can be received into this fridge again.',
        confirm: on ? 'Deactivate' : 'Activate');
    if (ok) await _save(unit, {'active': !on}, on ? 'Fridge deactivated.' : 'Fridge activated.');
  }

  void _view(RecordRow u) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${u['name']} · ${u['code']}'),
        content: SizedBox(
          width: 520,
          child: FieldList([
            ('Storage type', u['storageType']?.toString()),
            ('Capacity limit', u['capacityMl'] == null ? 'Not set' : ml(u['capacityMl'])),
            ('Occupied', ml(u['occupiedMl'])),
            ('Remaining', u['remainingMl'] == null ? '—' : ml(u['remainingMl'])),
            ('Status', u['active'] == true ? 'Active' : 'Inactive'),
          ], minColumnWidth: 200),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  String _cap(dynamic v) => v == null ? '—' : ml(v);

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.auth.user!.canDo('storage', 'create'))
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Create fridge')),
        ),
      gap,
      FilterToolbar(query: _q, searchHint: 'Code, name or location', filters: const [
        FilterOption('storageType', 'Storage type', ['Unpasteurized', 'Pasteurized']),
        FilterOption('active', 'Status', ['true', 'false'], labels: {'true': 'Active', 'false': 'Inactive'}),
      ]),
      PortalTable(
        query: _q,
        emptyMessage: "No fridges yet. Create the milk bank's fridges and freezers.",
        onRowTap: _view,
        columns: [
          TableCol.field('Name', 'name', sortKey: 'name', flex: 2),
          TableCol.field('Code', 'code', sortKey: 'code'),
          TableCol.field('Storage type', 'storageType', sortKey: 'storageType'),
          TableCol('Capacity limit', (r) => Text(_cap(r['capacityMl'])), sortKey: 'capacityMl', numeric: true, text: (r) => _cap(r['capacityMl'])),
          TableCol('Occupied', (r) => Text(ml(r['occupiedMl'])), sortKey: 'occupiedMl', numeric: true, text: (r) => ml(r['occupiedMl'])),
          TableCol('Remaining', (r) => Text(_cap(r['remainingMl'])), sortKey: 'remainingMl', numeric: true, text: (r) => _cap(r['remainingMl'])),
          TableCol('Status', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(r['active'] == true ? 'Active' : 'Inactive')),
              text: (r) => r['active'] == true ? 'Active' : 'Inactive'),
        ],
        rowActions: [
          RowAction('View', Icons.visibility_outlined, _view),
          if (_admin) ...[
            RowAction('Edit', Icons.edit_outlined, _edit),
            RowAction('Deactivate', Icons.block, _toggle, visible: (r) => r['active'] == true, destructive: true),
            RowAction('Activate', Icons.check_circle_outline, _toggle, visible: (r) => r['active'] != true),
          ],
        ],
      ),
    ]);
  }
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({this.unit, required this.onSave});
  final Map<String, dynamic>? unit;
  final Future<void> Function(Map<String, dynamic> body) onSave;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.unit?['name']?.toString());
  late final _capacity = TextEditingController(text: widget.unit?['capacityMl']?.toString());
  late bool _active = widget.unit?['active'] != false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave({
        'name': _name.text.trim(),
        'capacityMl': int.parse(_capacity.text.trim()),
        // Only the three form fields. The server fills in code, facility and the
        // internal storage type (Unpasteurized) on create, and keeps them on edit.
        'active': _active,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.unit != null;
    return AlertDialog(
      title: Text(editing ? 'Edit fridge' : 'Create fridge'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextFormField(
                  controller: _name,
                  enabled: !_saving,
                  maxLength: 100,
                  autofocus: !editing,
                  decoration: const InputDecoration(labelText: 'Fridge name'),
                  validator: (v) => Validators.required(v, 'Fridge name'),
                ),
                TextFormField(
                  controller: _capacity,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Capacity limit (mL)',
                    helperText: editing ? 'Currently holds ${ml(widget.unit?['occupiedMl'])}.' : null,
                  ),
                  validator: (v) {
                    final n = int.tryParse((v ?? '').trim());
                    if (n == null || n <= 0) return 'Enter a whole number of mL greater than 0';
                    final held = num.tryParse('${widget.unit?['occupiedMl'] ?? 0}') ?? 0;
                    if (n < held) return 'This fridge already holds ${ml(held)}. The limit cannot be lower.';
                    return null;
                  },
                ),
                gap,
                Row(children: [
                  Expanded(child: Text(_active ? 'Active' : 'Inactive')),
                  Switch(value: _active, onChanged: _saving ? null : (v) => setState(() => _active = v)),
                ]),
                if (_error != null) ...[
                  gap,
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ]),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _submit, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }
}
