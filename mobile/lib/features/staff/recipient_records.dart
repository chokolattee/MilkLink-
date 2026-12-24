import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import '../recipient/recipient_pages.dart' show childFacts;

String guardianName(Map<String, dynamic> g) => [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ');

/// "Open on the website" note for tasks kept off the phone (account issuing, archiving, bulk work).
class WebsiteNote extends StatelessWidget {
  const WebsiteNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Inset(InfoBanner(text, icon: Icons.desktop_windows_outlined));
}

class RecipientsMobile extends StatefulWidget {
  const RecipientsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<RecipientsMobile> createState() => _RecipientsMobileState();
}

class _RecipientsMobileState extends State<RecipientsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/recipients', sortKey: 'registrationDate');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Recipient ID, child, guardian or contact',
      emptyMessage: 'No recipients match.',
      filters: [
        const MobileFilter('status', 'Recipient status', ['Pending', 'Active', 'Inactive', 'Archived']),
        MobileFilter('latestRequestStatus', 'Latest request', requestStatusLabels.keys.toList(), labels: requestStatusLabels),
      ],
      sorts: const [
        MobileSort('registrationDate', 'Newest first'),
        MobileSort('childName', 'Child name', ascending: true),
        MobileSort('guardian', 'Guardian name', ascending: true),
      ],
      itemBuilder: (context, r) {
        final g = mapOf(r['guardian']);
        final latest = mapOf(r['latestRequest']);
        return RecordCard(
          title: '${mapOf(r['child'])['name'] ?? 'Recipient'}',
          subtitle: '${r['recipientCode']}',
          status: '${r['status']}',
          lines: [
            (Icons.person_outline, guardianName(g)),
            (Icons.phone_outlined, '${g['contactNumber'] ?? ''}'),
            if (latest.isNotEmpty) (Icons.assignment_outlined, 'Latest request ${latest['requestNumber']} · ${requestLabel(r['latestRequestStatus'])}'),
          ],
          onTap: () => milkLinkGo(context, '${Modules.recipients.path}/${r['_id']}'),
        );
      },
    );
  }
}

class RecipientRecordMobile extends StatefulWidget {
  const RecipientRecordMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<RecipientRecordMobile> createState() => _RecipientRecordMobileState();
}

class _RecipientRecordMobileState extends State<RecipientRecordMobile> {
  bool _busy = false;
  ApiClient get _api => widget.auth.api;

  Future<void> _assess(Map<String, dynamic> rec, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AssessmentSheet(current: mapOf(rec['assessment'])),
    );
    if (body == null || !mounted) return;
    setState(() => _busy = true);
    await runAction(context, () => _api.put('/recipients/${widget.id}/assessment', body: body), 'Assessment saved.', reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final canManage = widget.auth.user!.canDo('recipients', 'edit');
    return MobileAsync<(Map<String, dynamic>, List<Map<String, dynamic>>)>(
      load: () async {
        final r = await Future.wait([
          _api.get('/recipients/${widget.id}'),
          _api.get('/requests', query: {'recipient': widget.id, 'sort': '-requestDate', 'limit': '10'}),
        ]);
        return (mapOf(r[0].data), asMaps(r[1].data));
      },
      builder: (context, data, reload) {
        final (rec, requests) = data;
        final g = mapOf(rec['guardian']);
        final a = mapOf(rec['assessment']);
        final app = mapOf(rec['application']);
        final archived = rec['archivedAt'] != null;
        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${mapOf(rec['child'])['name'] ?? 'Recipient'}',
            status: archived ? 'Archived' : '${rec['status']}',
            icon: Icons.child_care_outlined,
            message: '${rec['recipientCode']} · registered ${day(rec['registrationDate'])}',
          ),
          // Permanent profile QR code (recipients with an account only).
          if (rec['user'] != null) Inset(ProfileQrCard(api: _api, recipientId: widget.id, size: 180)),
          SectionCard(
            title: 'Assessment',
            trailing: canManage && rec['status'] == 'Active' && !archived
                ? TextButton(onPressed: _busy ? null : () => _assess(rec, reload), child: Text(a.isEmpty ? 'Record' : 'Update'))
                : null,
            child: a.isEmpty
                ? const Text('No assessment is on record yet.')
                : FactList([
                    ('Assessed quantity', ml(a['assessedQuantityMl'])),
                    ('Period', '${day(a['periodStart'])} to ${day(a['periodEnd'])}'),
                    ('Assessed on', day(a['assessedAt'])),
                    ('Notes', a['notes']?.toString()),
                  ]),
          ),
          SectionCard(
            title: 'Parent / guardian',
            child: FactList([
              ('Name', guardianName(g)),
              ('Relationship', g['relationship']?.toString()),
              ('Contact number', g['contactNumber']?.toString()),
              ('Email', g['email']?.toString() ?? 'Not provided'),
              ('Address', [g['street'], g['barangay'], g['city'], g['province']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
              ('Account', rec['user'] == null ? 'No account' : statusLabel('${rec['accountStatus']}')),
            ]),
          ),
          SectionCard(title: 'Child', child: FactList(childFacts(mapOf(rec['child'])))),
          SectionCard(
            title: 'Milk requests',
            child: requests.isEmpty ? const Text('No requests yet.') : Column(children: [for (final r in requests) _requestTile(context, r)]),
          ),
          if (app.isNotEmpty)
            SectionCard(
              title: 'Application ${app['referenceNumber'] ?? ''}',
              trailing: StatusBadge('${app['status']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (canManage)
                  OutlinedButton(
                      style: wideOutlined,
                      onPressed: () => milkLinkGo(context, '/app/applications/recipient/${app['_id']}'),
                      child: const Text('Open application')),
                if (mapOf(app['pdf'])['status'] == 'Generated') ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: wideButton,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Signed PDF'),
                    onPressed: () => openSignedLink(context, () async => (await _api.get('/recipient-applications/${app['_id']}/pdf', query: {'download': 'true'})).data),
                  ),
                ],
              ]),
            ),
          if (canManage && !archived) const WebsiteNote('Issuing an account and archiving a recipient are done on the MilkLink website.'),
        ];
      },
    );
  }

  Widget _requestTile(BuildContext context, Map<String, dynamic> r) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('${r['requestNumber']} · ${ml(r['requestedQuantityMl'])}'),
        subtitle: Text('${r['requestType']} · ${day(r['requestDate'])}'),
        trailing: StatusBadge(requestLabel(r['status'])),
        onTap: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
      );
}

class _AssessmentSheet extends StatefulWidget {
  const _AssessmentSheet({required this.current});
  final Map<String, dynamic> current;

  @override
  State<_AssessmentSheet> createState() => _AssessmentSheetState();
}

class _AssessmentSheetState extends State<_AssessmentSheet> {
  final _form = GlobalKey<FormState>();
  late final _qty = TextEditingController(text: '${widget.current['assessedQuantityMl'] ?? ''}');
  final _notes = TextEditingController();
  late DateTimeRange? _period = widget.current.isEmpty
      ? null
      : DateTimeRange(start: parseDate(widget.current['periodStart']) ?? DateTime.now(), end: parseDate(widget.current['periodEnd']) ?? DateTime.now());
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Record assessment', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const InfoBanner('The previous assessment is kept in the history. Enter the quantity as assessed by the clinician.'),
              if (_error != null) ErrorBanner(_error!),
              TextFormField(
                controller: _qty,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Assessed quantity (mL) *'),
                validator: (v) => (num.tryParse((v ?? '').trim()) ?? -1) >= 0 ? null : 'Enter the assessed quantity',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: wideOutlined,
                icon: const Icon(Icons.date_range),
                label: Text(_period == null ? 'Choose assessment period *' : '${formatDate(_period!.start)} to ${formatDate(_period!.end)}'),
                onPressed: () async {
                  final now = DateTime.now();
                  final r = await showDateRangePicker(context: context, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 1), initialDateRange: _period);
                  if (r != null) setState(() => _period = r);
                },
              ),
              TextFormField(controller: _notes, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
              FilledButton(
                style: wideButton,
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  if (_period == null) {
                    setState(() => _error = 'Choose the assessment period.');
                    return;
                  }
                  Navigator.pop(context, <String, dynamic>{
                    'assessedQuantityMl': num.parse(_qty.text.trim()),
                    'periodStart': formatDate(_period!.start),
                    'periodEnd': formatDate(_period!.end),
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                  });
                },
                child: const Text('Save assessment'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
