import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import '../../components/screening_decision_dialog.dart';
import '../../components/screening_decision_panel.dart';

String _donorName(Map<String, dynamic> d) => [d['firstName'], d['middleName'], d['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ');

/// Donor records with eligibility, verification and account columns.
class DonorManagementPage extends StatefulWidget {
  const DonorManagementPage({super.key, required this.auth, this.eligibility});
  final AuthController auth;
  final String? eligibility;

  @override
  State<DonorManagementPage> createState() => _DonorManagementPageState();
}

class _DonorManagementPageState extends State<DonorManagementPage> {
  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: '/donors',
    sortKey: 'applicationDate',
    filters: {if (widget.eligibility != null) 'eligibilityStatus': widget.eligibility!},
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(RecordRow r) => milkLinkGo(context, '/app/donors/${r['_id']}');

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Donor Management',
      subtitle: 'Registered donors, their screening status and their donations.',
      actions: [
        OutlinedButton.icon(onPressed: () => _findByQr(context), icon: const Icon(Icons.qr_code_2), label: const Text('Find by QR code')),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Donor code, name or contact number',
          filters: const [
            FilterOption('eligibilityStatus', 'Screening status', donorScreeningStatuses),
            FilterOption('verificationStatus', 'Verification', ['Unverified', 'Verified']),
            FilterOption('donorType', 'Donor type', ['Community', 'Private', 'Employee']),
            FilterOption('hasAccount', 'Account', ['true', 'false'], labels: {'true': 'Has account', 'false': 'No account'}),
            FilterOption('includeArchived', 'Archived', ['true'], labels: {'true': 'Include archived'}),
          ],
        ),
        PortalTable(
          query: _q,
          onRowTap: _open,
          columns: [
            TableCol.field('Donor code', 'donorCode', sortKey: 'donorCode'),
            TableCol('Name', (r) => Text(_donorName(r), overflow: TextOverflow.ellipsis), sortKey: 'lastName', flex: 2, text: _donorName),
            TableCol.field('Contact number', 'contactNumber'),
            TableCol.field('Type', 'donorType', sortKey: 'donorType'),
            TableCol('Registered', (r) => Text(day(r['applicationDate'])), sortKey: 'applicationDate', text: (r) => day(r['applicationDate'])),
            TableCol.status('Verification', 'verificationStatus'),
            TableCol.status('Screening status', 'eligibilityStatus', sortKey: 'eligibilityStatus'),
          ],
          rowActions: [RowAction('Open record', Icons.open_in_new, _open)],
        ),
      ],
    );
  }

  /// A USB or Bluetooth QR scanner types the code into the field; the server
  /// checks this account's permission before returning anything.
  Future<void> _findByQr(BuildContext context) async {
    final payload = await showDialog<String>(context: context, builder: (_) => const _QrLookupDialog());
    if (payload == null || !context.mounted) return;
    try {
      final p = await resolveProfileQr(widget.auth.api, payload);
      if (!context.mounted) return;
      milkLinkGo(context, p['kind'] == 'donor' ? '/app/donors/${p['id']}' : '/app/recipients/${p['id']}');
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.status == 404 ? 'No profile you are allowed to view matches this code.' : e.message);
    }
  }
}

class _QrLookupDialog extends StatefulWidget {
  const _QrLookupDialog();

  @override
  State<_QrLookupDialog> createState() => _QrLookupDialogState();
}

class _QrLookupDialogState extends State<_QrLookupDialog> {
  final _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    if (!isProfileQr(_c.text)) {
      setState(() => _error = 'This is not a MilkLink profile QR code.');
      return;
    }
    Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Find by QR code'),
      content: SizedBox(
        width: 460,
        child: TextField(
          controller: _c,
          autofocus: true,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: 'Scan the code with a QR scanner, or paste it', errorText: _error),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Open profile')),
      ],
    );
  }
}

/// One donor: profile, children, eligibility, application and donations.
class DonorRecordPage extends StatefulWidget {
  const DonorRecordPage({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<DonorRecordPage> createState() => _DonorRecordPageState();
}

class _DonorRecordPageState extends State<DonorRecordPage> {
  late final PagedQuery _donations = PagedQuery(api: widget.auth.api, path: '/donations', sortKey: 'collectionDate', pageSize: 10, fixed: {'donor': widget.id})
    ..load();
  bool _busy = false;

  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _donations.dispose();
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

  Future<void> _issueAccount(Map<String, dynamic> d, Future<void> Function() reload) async {
    setState(() => _busy = true);
    try {
      final r = mapOf((await _api.post('/donors/${widget.id}/account')).data);
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: _donorName(d), credentials: mapOf(r['credentials']).isEmpty ? r : mapOf(r['credentials']));
      await reload();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get('/donors/${widget.id}')).data),
      builder: (context, d, reload) {
        final addr = mapOf(d['address']);
        final app = mapOf(d['latestApplication']);
        final archived = d['archivedAt'] != null;
        return DetailWorkspace(
          title: _donorName(d),
          subtitle: '${d['donorCode']} · ${d['donorType']} donor · registered ${day(d['applicationDate'])}',
          status: archived ? 'Archived' : '${d['eligibilityStatus']}',
          onBack: () => milkLinkGo(context, Modules.donors.path),
          actions: [
            if (d['user'] == null && !archived)
              OutlinedButton.icon(onPressed: _busy ? null : () => _issueAccount(d, reload), icon: const Icon(Icons.key_outlined), label: const Text('Issue account')),
            if (!archived)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await showDecisionDialog(context,
                            title: 'Archive donor?',
                            message: 'Archived donors are hidden from active lists. Their donations and records are kept.',
                            confirm: 'Archive',
                            destructive: true);
                        if (ok != null) await _run(() => _api.post('/donors/${widget.id}/archive'), reload, 'Donor archived.');
                      },
                icon: const Icon(Icons.archive_outlined, color: MilkLinkColors.error),
                label: const Text('Archive', style: TextStyle(color: MilkLinkColors.error)),
              ),
          ],
          main: [
            if (_busy) const LinearProgressIndicator(),
            Panel(
              title: 'Personal information',
              child: FieldList([
                ('Name', _donorName(d)),
                ('Date of birth', day(d['dateOfBirth'])),
                ('Contact number', d['contactNumber']?.toString()),
                ('Email', d['email']?.toString() ?? 'Not provided'),
                ('Address', [addr['street'], addr['barangay'], addr['city']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
                ('Account', d['user'] == null ? 'No account' : statusLabel('${d['accountStatus']}')),
              ]),
            ),
            Panel(
              title: 'Children',
              child: asMaps(d['children']).isEmpty
                  ? const Text('No children recorded.')
                  : Column(children: [
                      for (final c in asMaps(d['children']))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.child_care_outlined),
                          title: Text('${c['name']}'),
                          subtitle: Text([day(c['dateOfBirth']), if (c['sex'] != null) '${c['sex']}'].join(' · ')),
                        ),
                    ]),
            ),
            Panel(
              title: 'Donations',
              child: PortalTable(
                query: _donations,
                cardBreakpoint: 560,
                emptyMessage: 'No donations recorded.',
                onRowTap: (r) => milkLinkGo(context, '/app/donations/${r['_id']}'),
                columns: [
                  TableCol.field('Reference', 'donationCode', sortKey: 'donationCode'),
                  TableCol('Collected', (r) => Text(day(r['collectionDate'])), sortKey: 'collectionDate', text: (r) => day(r['collectionDate'])),
                  TableCol('Total volume', (r) => Text(donationVolumeText(r)), numeric: true, text: donationVolumeText),
                  TableCol('Stage', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(donationStageNames['${r['donationStage']}'] ?? '${r['donationStage']}')),
                      flex: 2, text: (r) => donationStageNames['${r['donationStage']}'] ?? '${r['donationStage']}'),
                ],
              ),
            ),
          ],
          side: [
            // Government-ID-style donor card with the permanent donor QR (every donor,
            // with or without an account). Personal details reveal only on request.
            DonorIdCard(api: _api, donorId: widget.id, canViewPersonal: widget.auth.user!.canDo('donors', 'view')),
            ScreeningDecisionPanel(
              donor: d,
              trailing: !archived && d['verificationStatus'] == 'Verified' && widget.auth.user!.canDo('donors', 'review')
                  ? TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              final body = await showDialog<Map<String, dynamic>>(
                                context: context,
                                builder: (_) => ScreeningDecisionDialog(current: '${d['eligibilityStatus']}', postpartum: d['postpartumEligibility']),
                              );
                              if (body != null) await _run(() => _api.patch('/donors/${widget.id}/eligibility', body: body), reload, 'Screening decision saved.');
                            },
                      child: const Text('Record decision'),
                    )
                  : null,
            ),
            if (asMaps(d['eligibilityHistory']).isNotEmpty)
              Panel(
                title: 'Decision history',
                child: Column(children: [
                  for (final h in asMaps(d['eligibilityHistory']).reversed)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${h['from'] == null ? '' : '${statusLabel('${h['from']}')} to '}${statusLabel('${h['to']}')}'),
                      subtitle: Text([when(h['at']), mapOf(h['by'])['fullName'], h['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
                    ),
                ]),
              ),
            Panel(
              title: 'Latest application',
              child: app.isEmpty
                  ? const Text('No application linked.')
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FieldList([
                        ('Reference', app['referenceNumber']?.toString()),
                        ('Status', statusLabel('${app['status']}')),
                        ('Submitted', day(app['submittedAt'])),
                      ], minColumnWidth: 140),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton(
                            onPressed: () => milkLinkGo(context, '/app/applications/donor/${app['_id']}'), child: const Text('Open application')),
                        if (mapOf(app['pdf'])['status'] == 'Generated')
                          FilledButton.icon(
                            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                            label: const Text('Signed PDF'),
                            onPressed: () => openSignedLink(
                                context, () async => (await _api.get('/donor-applications/${app['_id']}/pdf', query: {'download': 'true'})).data),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      const Text('Eligibility decisions and screening results are recorded on the application page.', style: TextStyle(fontSize: 12)),
                    ]),
            ),
          ],
        );
      },
    );
  }
}
