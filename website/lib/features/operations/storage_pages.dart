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
import 'batch_pages.dart' show BatchQrLookupDialog;

/// Inventory by Stage A-D. Each donation is one total-volume inventory record
/// (no bags or bottles). It enters Stage A or B when a collection is recorded
/// and moves on only through the donor screening decision and the batch steps,
/// so there are no manual stage actions here. Batch inventory is a separate tab.
class StoragePage extends StatefulWidget {
  const StoragePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  /// Volume per stage A-D, from /inventory/stages.
  Map<String, dynamic> _stages = const {};
  int _version = 0;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _loadStages();
  }

  Future<void> _loadStages() async {
    try {
      final st = mapOf((await _api.get('/inventory/stages')).data);
      if (mounted) setState(() => _stages = st);
    } catch (_) {
      // Optional panel; hidden when the user lacks the permission.
    }
  }

  Future<void> _changed() async {
    setState(() => _version++);
    await _loadStages();
  }

  Widget _stagePanel() {
    final rows = asMaps(_stages['stages']);
    return KpiGrid(minCardWidth: 220, cards: [
      for (final s in rows)
        KpiCard(
          label: milkStageLabel(s['stage']),
          value: ml(s['volumeMl']),
          caption: [
            '${s['donations'] ?? 0} donation(s)',
            if (s['dispensable'] != null) 'Dispensable ${ml(mapOf(s['dispensable'])['volumeMl'])}',
            if (((mapOf(s['dispensable'])['reservedMl'] as num?) ?? 0) > 0) 'Reserved ${ml(mapOf(s['dispensable'])['reservedMl'])}',
            if (((mapOf(s['nearExpiration'])['batches'] as num?) ?? 0) > 0) 'Near expiry: ${mapOf(s['nearExpiration'])['batches']} batch(es)',
            if (((mapOf(s['expired'])['batches'] as num?) ?? 0) > 0) 'Expired: ${mapOf(s['expired'])['batches']} batch(es) (blocked)',
          ].join(' · '),
          icon: dispensableStage('${s['stage']}') ? Icons.verified_outlined : Icons.hourglass_bottom,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    final canDiscard = user.canDo('storage', 'edit');
    final canPrint = canPrintBatchLabel(user);
    return PortalPage(
      actions: [
        if (user.can(['batches:view']))
          OutlinedButton.icon(
            onPressed: () async {
              final payload = await showDialog<String>(context: context, builder: (_) => const BatchQrLookupDialog());
              if (payload == null || !context.mounted) return;
              try {
                final b = await resolveBatchQr(_api, payload);
                if (context.mounted) milkLinkGo(context, '${Modules.batches.path}/${b['id']}');
              } on ApiException catch (e) {
                if (context.mounted) showSnack(context, e.status == 404 ? 'No milk batch matches this code.' : e.message);
              }
            },
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Find batch by QR code'),
          ),
      ],
      title: 'Inventory and Storage',
      subtitle: 'One inventory record per donation, by Stage A-D. Each stage counts every donation once by its actual collected volume; '
          'Stage D milk is dispensed through its approved batch.',
      children: [
        if (asMaps(_stages['stages']).isNotEmpty) ...[_stagePanel(), gap],
        SectionTabs(tabs: [
          for (final s in milkStages)
            ('${milkStageLetters[s]}. ${statusLabel(s)}',
                () => _StageTab(key: ValueKey('$s$_version'), auth: widget.auth, stage: s, canDiscard: canDiscard, canPrint: canPrint, onChanged: _changed)),
          if (user.can(['batches:view'])) ('Batch inventory', () => _BatchInventoryTab(auth: widget.auth)),
          ('Fridges', () => FridgeTable(auth: widget.auth)),
        ]),
      ],
    );
  }
}

// ============================================================ stage tables

const _stageHelp = {
  'RawAwaitingDonorScreening': 'Stage A: raw milk awaiting completion and confirmation of donor screening. Not eligible for pasteurization or '
      'dispensing. It moves to Stage B when the donor is Qualified; discard it if the donor is deferred or disqualified.',
  'RawForPasteurization': 'Stage B: raw milk from a Qualified donor, awaiting pasteurization. Staff select these donations into a batch.',
  'PasteurizedAwaitingCulture': 'Stage C: pasteurized in its batch, awaiting laboratory culture results and verification. Not eligible for dispensing.',
  'PasteurizedForDispensing': 'Stage D: laboratory verification and final approval complete. Dispensed through the approved batch only.',
};

/// Donation inventory records in one stage: one row per donation, with its
/// donor reference, actual volume, storage, batch and QR code.
class _StageTab extends StatefulWidget {
  const _StageTab({super.key, required this.auth, required this.stage, required this.canDiscard, required this.canPrint, required this.onChanged});
  final AuthController auth;
  final String stage;
  final bool canDiscard;
  final bool canPrint;
  final Future<void> Function() onChanged;

  @override
  State<_StageTab> createState() => _StageTabState();
}

class _StageTabState extends State<_StageTab> {
  ApiClient get _api => widget.auth.api;

  late final PagedQuery _q = PagedQuery(
    api: _api,
    path: '/inventory',
    sortKey: 'storageDate',
    fixed: {'stage': widget.stage},
  )..load();

  bool get _raw => widget.stage == 'RawAwaitingDonorScreening' || widget.stage == 'RawForPasteurization';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _openDonation(RecordRow r) => milkLinkGo(context, '${Modules.donations.path}/${r['_id']}');

  void _openBatch(RecordRow r) {
    final b = mapOf(r['batch']);
    if (b.isNotEmpty) milkLinkGo(context, '${Modules.batches.path}/${b['_id'] ?? b['id']}');
  }

  void _showQr(RecordRow r) => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text('${r['donationCode']}'),
          // Fixed width: AlertDialog measures its content's intrinsic width.
          content: SizedBox(width: 280, child: DonationQrCard(api: _api, donationId: '${r['_id']}', size: 200)),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );

  Future<void> _discard(RecordRow r) async {
    final reason = await showDecisionDialog(context,
        title: 'Discard ${r['donationCode']}?',
        requireReason: true,
        reasonLabel: 'Reason',
        destructive: true,
        confirm: 'Discard',
        message: '${donationVolumeText(r)} of raw milk leaves stock and the donation becomes Rejected. This cannot be undone.');
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await _api.post('/inventory/${r['_id']}/discard', body: {'reason': reason.trim()});
      if (mounted) showSnack(context, '${r['donationCode']} discarded.');
      await widget.onChanged();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  String _fridge(RecordRow r) => [r['facility'], r['storageUnit']].where((x) => x != null && '$x'.isNotEmpty).join(' / ');

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InfoBanner(_stageHelp[widget.stage] ?? ''),
      gap,
      FilterToolbar(
        query: _q,
        searchHint: 'Donation, donor or batch reference',
        filters: const [
          FilterOption('assigned', 'Batch', ['false', 'true'], labels: {'false': 'Not in a batch', 'true': 'Assigned to a batch'}),
        ],
      ),
      PortalTable(
        query: _q,
        emptyMessage: 'No donations in this stage.',
        onRowTap: _openDonation,
        columns: [
          TableCol.field('Donation', 'donationCode', sortKey: 'donationCode'),
          TableCol('Donor', (r) => Text(donorReferenceText(r['donor']), overflow: TextOverflow.ellipsis), flex: 2, text: (r) => donorReferenceText(r['donor'])),
          TableCol('Collected volume', (r) => Text(donationVolumeText(r)), sortKey: 'totalVolumeMl', numeric: true, text: donationVolumeText),
          TableCol('Collected', (r) => Text(day(r['collectionDate'])), sortKey: 'collectionDate', text: (r) => day(r['collectionDate'])),
          TableCol('Stored', (r) => Text(day(r['storageDate'])), sortKey: 'storageDate', text: (r) => day(r['storageDate'])),
          TableCol('Fridge', (r) => Text(_fridge(r), overflow: TextOverflow.ellipsis), sortKey: 'storageUnit', flex: 2, text: _fridge),
          TableCol('Batch', (r) => Text('${mapOf(r['batch'])['batchNumber'] ?? 'Not assigned'}'), text: (r) => '${mapOf(r['batch'])['batchNumber'] ?? ''}'),
          if (_raw)
            TableCol('Shelf life', (r) {
              final s = mapOf(r['shelfLife']);
              final bad = s['state'] == 'Expired' || s['state'] == 'NearExpiration';
              return Text(shelfLifeText(s), style: bad ? const TextStyle(color: MilkLinkColors.error, fontWeight: FontWeight.w600) : null);
            }, flex: 2, text: (r) => shelfLifeText(r['shelfLife'])),
        ],
        rowActions: [
          RowAction('Open donation', Icons.open_in_new, _openDonation),
          RowAction('Donation QR code', Icons.qr_code_2, _showQr),
          RowAction('Open batch', Icons.science_outlined, _openBatch, visible: (r) => mapOf(r['batch']).isNotEmpty),
          if (widget.canPrint && !_raw)
            RowAction('Print batch label', Icons.print_outlined, (r) {
              final b = mapOf(r['batch']);
              final id = b['_id'] ?? b['id'];
              if (id != null) printBatchLabel(context, _api, '$id');
            }, visible: (r) => mapOf(r['batch']).isNotEmpty),
          if (widget.canDiscard && _raw)
            RowAction('Discard', Icons.delete_outline, _discard,
                visible: (r) => r['inventoryState'] == 'InStock' && mapOf(r['batch']).isEmpty, destructive: true),
        ],
      ),
    ]);
  }
}

/// Batch inventory: every batch with its donations, donors, total volume,
/// stage, laboratory and approval status, and expiration.
class _BatchInventoryTab extends StatefulWidget {
  const _BatchInventoryTab({required this.auth});
  final AuthController auth;

  @override
  State<_BatchInventoryTab> createState() => _BatchInventoryTabState();
}

class _BatchInventoryTabState extends State<_BatchInventoryTab> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/batches', sortKey: 'createdAt')..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _list(dynamic v) => ((v as List?) ?? const []).join(', ');

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterToolbar(
        query: _q,
        searchHint: 'Batch number or donation reference',
        filters: const [FilterOption('stage', 'Stage', milkStages, labels: milkStageLabels)],
      ),
      PortalTable(
        query: _q,
        emptyMessage: 'No batches yet.',
        onRowTap: (r) => milkLinkGo(context, '${Modules.batches.path}/${r['_id']}'),
        columns: [
          TableCol.field('Batch', 'batchNumber', sortKey: 'batchNumber'),
          TableCol('Donations', (r) => Text('${r['donationCount'] ?? ''}'), numeric: true, text: (r) => '${r['donationCount'] ?? ''}'),
          TableCol('Donation refs', (r) => Text(_list(r['donationReferences']), overflow: TextOverflow.ellipsis), flex: 2, text: (r) => _list(r['donationReferences'])),
          TableCol('Donor refs', (r) => Text(_list(r['donorReferences']), overflow: TextOverflow.ellipsis), flex: 2, text: (r) => _list(r['donorReferences'])),
          TableCol('Total volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
          TableCol('Available', (r) => Text(ml(r['availableVolumeMl'])), numeric: true, text: (r) => ml(r['availableVolumeMl'])),
          TableCol('Stage', (r) => Text(r['stage'] == null ? 'Rejected' : milkStageLabel(r['stage']), overflow: TextOverflow.ellipsis), flex: 2,
              text: (r) => milkStageLabel(r['stage'])),
          TableCol('Lab', (r) => Text('${r['labStatus'] ?? 'Pending'}'), text: (r) => '${r['labStatus'] ?? ''}'),
          TableCol('Approval', (r) => Text('${r['approvalStatus'] ?? 'Pending'}'), text: (r) => '${r['approvalStatus'] ?? ''}'),
          TableCol('Expires', (r) => Text(day(mapOf(r['expiration'])['expirationDate'])), text: (r) => day(mapOf(r['expiration'])['expirationDate'])),
        ],
        rowActions: [
          RowAction('Open batch', Icons.open_in_new, (r) => milkLinkGo(context, '${Modules.batches.path}/${r['_id']}')),
          if (canPrintBatchLabel(widget.auth.user!))
            RowAction('Print batch label', Icons.print_outlined, (r) => printBatchLabel(context, widget.auth.api, '${r['_id']}', batch: r)),
        ],
      ),
    ]);
  }
}

// ============================================================ fridge picker

/// Active fridges of one storage type with room for [neededMl], as a radio list.
/// Used when recording a collection (Unpasteurized) and completing
/// pasteurization (Pasteurized). The server repeats every check.
class FridgePicker extends StatefulWidget {
  const FridgePicker({super.key, required this.api, required this.storageType, required this.neededMl, required this.selected, required this.onSelected, this.enabled = true});
  final ApiClient api;
  final String storageType;
  final num neededMl;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final bool enabled;

  @override
  State<FridgePicker> createState() => _FridgePickerState();
}

class _FridgePickerState extends State<FridgePicker> {
  List<Map<String, dynamic>>? _units;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units', query: {'storageType': widget.storageType}).then((r) {
      if (mounted) setState(() => _units = asMaps(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  String? _blocked(Map<String, dynamic> u) {
    if (u['capacityMl'] == null) return 'No maximum capacity set';
    if (((u['remainingMl'] as num?) ?? 0) < widget.neededMl) return 'Not enough room';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final units = _units;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) ErrorBanner(_error!),
      if (units == null && _error == null) const LinearProgressIndicator(),
      if (units != null && units.isEmpty)
        InfoBanner('No active ${widget.storageType} fridge exists. An admin must first add one under Inventory and Storage > Fridges.'),
      if (units != null)
        for (final u in units)
          () {
            final blocked = _blocked(u);
            final id = '${u['_id']}';
            return ListTile(
              enabled: blocked == null && widget.enabled,
              selected: widget.selected == id,
              leading: Icon(widget.selected == id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              onTap: () => widget.onSelected(id),
              contentPadding: EdgeInsets.zero,
              title: Text('${u['name']} · ${u['code']}'),
              subtitle: Text([
                'Max ${u['capacityMl'] == null ? '—' : ml(u['capacityMl'])} · Occupied ${ml(u['occupiedMl'])} · '
                    'Remaining ${u['remainingMl'] == null ? '—' : ml(u['remainingMl'])}',
                if (blocked != null) blocked,
              ].join('\n')),
            );
          }(),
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
        message: on ? 'Milk can no longer be stored in this fridge. Stored milk stays recorded.' : 'Milk can be stored in this fridge again.',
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
            ('Storage type', storageTypeLabels['${u['storageType']}'] ?? u['storageType']?.toString()),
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
        FilterOption('storageType', 'Storage type', ['Unpasteurized', 'Pasteurized'], labels: storageTypeLabels),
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
          // Only pasteurized fridges hold batches.
          if (canPrintBatchLabel(widget.auth.user!))
            RowAction('Print batch labels', Icons.print_outlined,
                (r) => showDialog<void>(context: context, builder: (_) => _FridgeBatchLabels(api: widget.auth.api, unit: r)),
                visible: (r) => r['storageType'] == 'Pasteurized'),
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

/// The pasteurized batches kept in one fridge, each with a print button for its
/// QR label (the same label as the batch details page).
class _FridgeBatchLabels extends StatefulWidget {
  const _FridgeBatchLabels({required this.api, required this.unit});
  final ApiClient api;
  final RecordRow unit;

  @override
  State<_FridgeBatchLabels> createState() => _FridgeBatchLabelsState();
}

class _FridgeBatchLabelsState extends State<_FridgeBatchLabels> {
  List<Map<String, dynamic>>? _batches;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await widget.api.get('/batches', query: {'storageUnit': '${widget.unit['code']}', 'limit': '100'});
      final list = asMaps(res.data).where((b) => b['stage'] == 'PasteurizedAwaitingCulture' || b['stage'] == 'PasteurizedForDispensing').toList();
      if (mounted) setState(() => _batches = list);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _batches;
    return AlertDialog(
      title: Text('Batch labels · ${widget.unit['name']}'),
      content: SizedBox(
        width: 480,
        child: _error != null
            ? Text(_error!)
            : list == null
                ? const Center(heightFactor: 2, child: CircularProgressIndicator())
                : list.isEmpty
                    ? const Text('No pasteurized batch is stored in this fridge.')
                    : ListView(shrinkWrap: true, children: [
                        for (final b in list)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.science_outlined),
                            title: Text('${b['batchNumber'] ?? '—'}'),
                            subtitle: Text('${b['donationCount'] ?? 0} donation(s) · ${ml(b['totalVolumeMl'])} · ${milkStageLabel(b['stage'])}'),
                            trailing: IconButton(
                              tooltip: 'Print batch label',
                              icon: const Icon(Icons.print_outlined),
                              onPressed: () => printBatchLabel(context, widget.api, '${b['_id'] ?? b['id']}'),
                            ),
                          ),
                      ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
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
  String? _storageType;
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
        // The storage type is chosen once, on create; it decides which milk the fridge holds.
        if (widget.unit == null) 'storageType': _storageType,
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
                if (editing)
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'Storage type', enabled: false),
                    child: Text(storageTypeLabels['${widget.unit!['storageType']}'] ?? '${widget.unit!['storageType']}'),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _storageType,
                    decoration: const InputDecoration(labelText: 'Storage type'),
                    items: [for (final e in storageTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                    onChanged: _saving ? null : (v) => setState(() => _storageType = v),
                    validator: (v) => v == null ? 'Choose the storage type' : null,
                  ),
                gap,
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
