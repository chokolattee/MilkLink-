import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

String _guardianName(Map<String, dynamic> g) => [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ');

String _age(dynamic dob) {
  final d = parseDate(dob);
  if (d == null) return '—';
  final days = DateTime.now().difference(d).inDays;
  if (days < 60) return '$days days';
  final months = (days / 30.44).floor();
  return months < 24 ? '$months months' : '${(months / 12).floor()} years';
}

List<(String, String?)> _childFields(Map<String, dynamic> c) => [
      ('Name', c['name']?.toString()),
      ('Date of birth', day(c['dateOfBirth'])),
      ('Age today', _age(c['dateOfBirth'])),
      ('Sex', c['sex']?.toString()),
      ('Birth weight', c['birthWeightKg'] == null ? null : '${c['birthWeightKg']} kg'),
      ('Gestation at birth', c['gestationWeeks'] == null ? null : '${c['gestationWeeks']} weeks'),
    ];

Widget _assessmentPanel(BuildContext context, Map<String, dynamic> rec, {Widget? trailing, bool staff = false}) {
  final a = mapOf(rec['assessment']);
  final history = asMaps(rec['assessmentHistory']);
  return Panel(
    title: 'Assessment',
    trailing: trailing,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (a.isEmpty)
        const Text('No assessment is on record yet.')
      else
        FieldList([
          ('Assessed quantity', ml(a['assessedQuantityMl'])),
          ('Period', '${day(a['periodStart'])} to ${day(a['periodEnd'])}'),
          ('Assessed on', day(a['assessedAt'])),
          ('Notes', a['notes']?.toString()),
        ], minColumnWidth: 200),
      if (!staff) ...[
        gap,
        const Text('Assessments are made by Human Milk Bank staff and cannot be changed here.', style: TextStyle(fontSize: 12)),
      ],
      if (history.isNotEmpty) ...[
        gap,
        Text('Previous assessments', style: Theme.of(context).textTheme.titleSmall),
        for (final h in history.reversed)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(ml(h['assessedQuantityMl'])),
            subtitle: Text('${day(h['periodStart'])} to ${day(h['periodEnd'])}${h['notes'] != null ? ' · ${h['notes']}' : ''}'),
          ),
      ],
    ]),
  );
}

// ============================================================ recipient's own pages

class ChildInfoPage extends StatelessWidget {
  const ChildInfoPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/recipients/me')).data),
      builder: (context, rec, _) {
        final c = mapOf(rec['child']);
        return PortalPage(
          title: 'Child Information',
          subtitle: 'As recorded from your signed application. Contact the Human Milk Bank to correct it.',
          children: [
            MemberGrid(minWidth: 220, maxColumns: 4, children: [
              _SummaryTile(icon: Icons.child_care, label: 'Age today', value: _age(c['dateOfBirth'])),
              _SummaryTile(icon: Icons.cake_outlined, label: 'Date of birth', value: day(c['dateOfBirth'])),
              _SummaryTile(icon: Icons.monitor_weight_outlined, label: 'Birth weight', value: c['birthWeightKg'] == null ? '—' : '${c['birthWeightKg']} kg'),
              _SummaryTile(icon: Icons.schedule, label: 'Gestation at birth', value: c['gestationWeeks'] == null ? '—' : '${c['gestationWeeks']} weeks'),
            ]),
            gap,
            Panel(title: '${c['name'] ?? 'Child'}', child: FieldList(_childFields(c))),
          ],
        );
      },
    );
  }
}

/// One headline figure on a recipient page: round icon, value, label.
class _SummaryTile extends StatelessWidget {
  const _SummaryTile({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(radius: 22, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12), child: Icon(icon, color: MilkLinkColors.primary)),
        const SizedBox(height: 12),
        Text(value, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        Text(label, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}

class AssessmentPage extends StatelessWidget {
  const AssessmentPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/recipients/me')).data),
      builder: (context, rec, _) => PortalPage(
        title: 'Assessment',
        subtitle: 'The assessed quantity limits how much milk can be approved for each request.',
        children: [
          if (mapOf(rec['assessment']).isNotEmpty) ...[
            MemberGrid(minWidth: 240, children: [
              _SummaryTile(icon: Icons.local_drink_outlined, label: 'Assessed quantity', value: ml(mapOf(rec['assessment'])['assessedQuantityMl'])),
              _SummaryTile(icon: Icons.event_available_outlined, label: 'Valid from', value: day(mapOf(rec['assessment'])['periodStart'])),
              _SummaryTile(icon: Icons.event_busy_outlined, label: 'Valid until', value: day(mapOf(rec['assessment'])['periodEnd'])),
            ]),
            gap,
          ],
          _assessmentPanel(context, rec),
        ],
      ),
    );
  }
}

// ============================================================ staff: recipient management

class RecipientManagementPage extends StatefulWidget {
  const RecipientManagementPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<RecipientManagementPage> createState() => _RecipientManagementPageState();
}

class _RecipientManagementPageState extends State<RecipientManagementPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/recipients', sortKey: 'registrationDate')..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(RecordRow r) => milkLinkGo(context, '/app/recipients/${r['_id']}');

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Recipient Management',
      subtitle: 'Registered recipients, their latest milk request and their records.',
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Recipient ID, child, guardian or contact number',
          filters: [
            const FilterOption('status', 'Recipient status', ['Pending', 'Active', 'Inactive', 'Archived']),
            FilterOption('latestRequestStatus', 'Latest request status', requestStatusLabels.keys.toList(), labels: requestStatusLabels),
            const FilterOption('hasAccount', 'Account', ['true', 'false'], labels: {'true': 'Has account', 'false': 'No account'}),
            const FilterOption('includeArchived', 'Archived', ['true'], labels: {'true': 'Include archived'}),
          ],
        ),
        PortalTable(
          query: _q,
          onRowTap: _open,
          columns: [
            TableCol.field('Recipient ID', 'recipientCode', sortKey: 'recipientCode'),
            TableCol('Recipient (child)', (r) => Text('${mapOf(r['child'])['name'] ?? ''}', overflow: TextOverflow.ellipsis),
                sortKey: 'childName', flex: 2, text: (r) => '${mapOf(r['child'])['name'] ?? ''}'),
            TableCol('Parent / guardian', (r) => Text(_guardianName(mapOf(r['guardian'])), overflow: TextOverflow.ellipsis),
                sortKey: 'guardian', flex: 2, text: (r) => _guardianName(mapOf(r['guardian']))),
            TableCol('Contact number', (r) => Text('${mapOf(r['guardian'])['contactNumber'] ?? ''}'),
                text: (r) => '${mapOf(r['guardian'])['contactNumber'] ?? ''}'),
            TableCol('Registered', (r) => Text(day(r['registrationDate'])), sortKey: 'registrationDate', text: (r) => day(r['registrationDate'])),
            TableCol.status('Status', 'status', sortKey: 'status'),
            TableCol('Latest request', (r) => Text('${mapOf(r['latestRequest'])['requestNumber'] ?? '—'}'),
                text: (r) => '${mapOf(r['latestRequest'])['requestNumber'] ?? ''}'),
            TableCol('Request status', (r) => r['latestRequestStatus'] == null ? const Text('—') : StatusBadge(requestLabel(r['latestRequestStatus'])),
                sortKey: 'latestRequestStatus', text: (r) => r['latestRequestStatus'] == null ? '' : requestLabel(r['latestRequestStatus'])),
          ],
          rowActions: [
            RowAction('Open record', Icons.open_in_new, _open),
            RowAction('Open latest request', Icons.assignment_outlined, (r) => milkLinkGo(context, '/app/requests/${mapOf(r['latestRequest'])['_id']}'),
                visible: (r) => mapOf(r['latestRequest'])['_id'] != null),
          ],
        ),
      ],
    );
  }
}

/// One recipient: profile, child, assessment, documents, signed PDF and request history.
class RecipientRecordPage extends StatefulWidget {
  const RecipientRecordPage({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<RecipientRecordPage> createState() => _RecipientRecordPageState();
}

class _RecipientRecordPageState extends State<RecipientRecordPage> {
  late final PagedQuery _requests = PagedQuery(api: widget.auth.api, path: '/requests', sortKey: 'requestDate', pageSize: 10, fixed: {'recipient': widget.id})
    ..load();
  bool _busy = false;

  ApiClient get _api => widget.auth.api;
  bool get _canManage => widget.auth.user!.canDo('recipients', 'edit');

  @override
  void dispose() {
    _requests.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call, Future<void> Function() reload, String done) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call();
      await reload();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assess(Map<String, dynamic> rec, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AssessmentDialog(current: mapOf(rec['assessment'])));
    if (body != null) await _run(() => _api.put('/recipients/${widget.id}/assessment', body: body), reload, 'Assessment saved.');
  }

  Future<void> _issueAccount(Map<String, dynamic> rec, Future<void> Function() reload) async {
    setState(() => _busy = true);
    try {
      final r = mapOf((await _api.post('/recipients/${widget.id}/account')).data);
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: _guardianName(mapOf(rec['guardian'])), credentials: mapOf(r['credentials']).isEmpty ? r : mapOf(r['credentials']));
      await reload();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _archive(Future<void> Function() reload) async {
    final ok = await showDecisionDialog(context,
        title: 'Archive recipient?',
        message: 'Archived recipients are hidden from the active list and cannot be edited. Their records are kept.',
        confirm: 'Archive',
        destructive: true);
    if (ok != null) await _run(() => _api.post('/recipients/${widget.id}/archive'), reload, 'Recipient archived.');
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get('/recipients/${widget.id}')).data),
      builder: (context, rec, reload) {
        final g = mapOf(rec['guardian']);
        final app = mapOf(rec['application']);
        final archived = rec['archivedAt'] != null;
        return DetailWorkspace(
          title: '${mapOf(rec['child'])['name'] ?? 'Recipient'}',
          subtitle: '${rec['recipientCode']} · registered ${day(rec['registrationDate'])}',
          status: archived ? 'Archived' : '${rec['status']}',
          onBack: () => milkLinkGo(context, Modules.recipients.path),
          actions: [
            if (_canManage && rec['user'] == null && !archived)
              OutlinedButton.icon(
                  onPressed: _busy ? null : () => _issueAccount(rec, reload), icon: const Icon(Icons.key_outlined), label: const Text('Issue account')),
            if (_canManage && !archived)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _archive(reload),
                icon: const Icon(Icons.archive_outlined, color: MilkLinkColors.error),
                label: const Text('Archive', style: TextStyle(color: MilkLinkColors.error)),
              ),
          ],
          main: [
            if (_busy) const LinearProgressIndicator(),
            PanelRow(children: [
              Panel(
                title: 'Parent / guardian',
                child: FieldList([
                  ('Name', _guardianName(g)),
                  ('Relationship', g['relationship']?.toString()),
                  ('Contact number', g['contactNumber']?.toString()),
                  ('Email', g['email']?.toString() ?? 'Not provided'),
                  ('Address', [g['street'], g['barangay'], g['city'], g['province']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
                  ('Account', rec['user'] == null ? 'No account' : statusLabel('${rec['accountStatus']}')),
                ], minColumnWidth: 200),
              ),
              Panel(title: 'Child', child: FieldList(_childFields(mapOf(rec['child'])), minColumnWidth: 160)),
            ]),
            Panel(
              title: 'Milk requests',
              child: PortalTable(
                query: _requests,
                emptyMessage: 'No requests yet.',
                cardBreakpoint: 560,
                onRowTap: (r) => milkLinkGo(context, '/app/requests/${r['_id']}'),
                columns: [
                  TableCol.field('Request no.', 'requestNumber', sortKey: 'requestNumber'),
                  TableCol('Date', (r) => Text(day(r['requestDate'])), sortKey: 'requestDate', text: (r) => day(r['requestDate'])),
                  TableCol.field('Type', 'requestType'),
                  TableCol('Requested', (r) => Text(ml(r['requestedQuantityMl'])), numeric: true, text: (r) => ml(r['requestedQuantityMl'])),
                  TableCol('Reserved', (r) => Text(ml(mapOf(r['reservation'])['reservedQuantityMl'])), numeric: true,
                      text: (r) => ml(mapOf(r['reservation'])['reservedQuantityMl'])),
                  TableCol('Status', (r) => StatusBadge(requestLabel(r['status'])), text: (r) => requestLabel(r['status'])),
                ],
              ),
            ),
          ],
          side: [
            // Permanent profile QR code (recipients with an account only).
            if (rec['user'] != null) Center(child: ProfileQrCard(api: _api, recipientId: widget.id, size: 160)),
            _assessmentPanel(
              context,
              rec,
              staff: true,
              trailing: _canManage && rec['status'] == 'Active' && !archived
                  ? TextButton(onPressed: _busy ? null : () => _assess(rec, reload), child: Text(mapOf(rec['assessment']).isEmpty ? 'Record' : 'Update'))
                  : null,
            ),
            Panel(
              title: 'Application',
              child: app.isEmpty
                  ? const Text('No application is linked.')
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FieldList([
                        ('Reference', app['referenceNumber']?.toString()),
                        ('Status', statusLabel('${app['status']}')),
                        ('Submitted', day(app['submittedAt'])),
                        ('Signed PDF', '${mapOf(app['pdf'])['status'] ?? 'Pending'}'),
                      ], minColumnWidth: 140),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        if (widget.auth.user!.can(['recipients.manage']))
                          OutlinedButton(onPressed: () => milkLinkGo(context, '/app/applications/recipient/${app['_id']}'), child: const Text('Open application')),
                        if (mapOf(app['pdf'])['status'] == 'Generated')
                          FilledButton.icon(
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                            label: const Text('Signed PDF'),
                            onPressed: () => openSignedLink(
                                context, () async => (await _api.get('/recipient-applications/${app['_id']}/pdf', query: {'download': 'true'})).data),
                          ),
                      ]),
                    ]),
            ),
            Panel(
              title: 'Supporting documents',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final id in ((rec['supportingDocuments'] as List?) ?? const []))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.description_outlined),
                    title: Text(id is Map ? '${id['originalFilename'] ?? 'Document'}' : 'Document'),
                    trailing: TextButton(
                      onPressed: () => openSignedLink(context, () async => (await _api.get('/files/${id is Map ? id['_id'] : id}/access')).data),
                      child: const Text('Open'),
                    ),
                  ),
                if (((rec['supportingDocuments'] as List?) ?? const []).isEmpty) const Text('None on the recipient record. See the application.'),
              ]),
            ),
          ],
        );
      },
    );
  }
}

class _AssessmentDialog extends StatefulWidget {
  const _AssessmentDialog({required this.current});
  final Map<String, dynamic> current;

  @override
  State<_AssessmentDialog> createState() => _AssessmentDialogState();
}

class _AssessmentDialogState extends State<_AssessmentDialog> {
  final _form = GlobalKey<FormState>();
  late final _qty = TextEditingController(text: '${widget.current['assessedQuantityMl'] ?? ''}');
  final _notes = TextEditingController();
  late DateTimeRange? _period = widget.current.isEmpty
      ? null
      : DateTimeRange(start: parseDate(widget.current['periodStart']) ?? DateTime.now(), end: parseDate(widget.current['periodEnd']) ?? DateTime.now());

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Record assessment'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const InfoBanner('The previous assessment is kept in the history. Enter the quantity as assessed by the clinician.'),
            TextFormField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Assessed quantity (mL) *'),
              validator: (v) => (num.tryParse((v ?? '').trim()) ?? -1) >= 0 ? null : 'Enter the assessed quantity',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range),
              label: Text(_period == null ? 'Choose assessment period *' : '${formatDate(_period!.start)} to ${formatDate(_period!.end)}'),
              onPressed: () async {
                final now = DateTime.now();
                final r = await showDateRangePicker(
                    context: context, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 1), initialDateRange: _period);
                if (r != null) setState(() => _period = r);
              },
            ),
            TextFormField(controller: _notes, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate() || _period == null) {
              if (_period == null) showSnack(context, 'Choose the assessment period.');
              return;
            }
            Navigator.pop(context, {
              'assessedQuantityMl': num.parse(_qty.text.trim()),
              'periodStart': formatDate(_period!.start),
              'periodEnd': formatDate(_period!.end),
              if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
            });
          },
          child: const Text('Save assessment'),
        ),
      ],
    );
  }
}
