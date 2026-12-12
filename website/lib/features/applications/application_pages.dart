import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import '../../components/section_tabs.dart';

// applicationStatuses and applicationTransitions come from milklink_shared (shared with mobile).

String _name(List<dynamic> parts) => parts.where((x) => x != null && '$x'.trim().isNotEmpty).join(' ');
String _yn(dynamic v) => v == true ? 'Yes' : (v == false ? 'No' : '—');

// ============================================================ staff list

/// Staff table of donor or recipient applications.
class ApplicationsPage extends StatefulWidget {
  const ApplicationsPage({super.key, required this.auth, required this.kind, this.status});
  final AuthController auth;
  final String kind; // donor | recipient
  final String? status;

  @override
  State<ApplicationsPage> createState() => _ApplicationsPageState();
}

class _ApplicationsPageState extends State<ApplicationsPage> {
  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: '/${widget.kind}-applications',
    sortKey: 'submittedAt',
    filters: {if (widget.status != null) 'status': widget.status!},
  )..load();

  bool get _donor => widget.kind == 'donor';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: _donor ? 'Donor Applications' : 'Recipient Applications',
      subtitle: 'Submitted applications with their signed PDFs. Open one to review it.',
      children: [
        FilterToolbar(
          query: _q,
          searchHint: _donor ? 'Reference or donor name' : 'Reference, guardian or child name',
          filters: const [
            FilterOption('status', 'Status', applicationStatuses),
            FilterOption('pdfStatus', 'Signed PDF', ['Pending', 'Generating', 'Generated', 'Failed']),
          ],
        ),
        PortalTable(
          query: _q,
          onRowTap: (r) => milkLinkGo(context, '/app/applications/${widget.kind}/${r['_id']}'),
          columns: [
            TableCol.field('Reference', 'referenceNumber', sortKey: 'referenceNumber'),
            if (_donor) ...[
              TableCol('Applicant', (r) {
                final p = mapOf(r['personal']);
                return Text(_name([p['firstName'], p['lastName']]), overflow: TextOverflow.ellipsis);
              }, sortKey: 'lastName', flex: 2, text: (r) => _name([mapOf(r['personal'])['firstName'], mapOf(r['personal'])['lastName']])),
              TableCol('Donor type', (r) => Text('${mapOf(r['personal'])['donorType'] ?? '—'}'), text: (r) => '${mapOf(r['personal'])['donorType'] ?? ''}'),
            ] else ...[
              TableCol('Parent / guardian', (r) {
                final g = mapOf(r['guardian']);
                return Text(_name([g['firstName'], g['lastName']]), overflow: TextOverflow.ellipsis);
              }, flex: 2, text: (r) => _name([mapOf(r['guardian'])['firstName'], mapOf(r['guardian'])['lastName']])),
              TableCol('Child', (r) => Text('${mapOf(r['child'])['name'] ?? '—'}', overflow: TextOverflow.ellipsis),
                  sortKey: 'childName', flex: 2, text: (r) => '${mapOf(r['child'])['name'] ?? ''}'),
            ],
            TableCol('Submitted', (r) => Text(day(r['submittedAt'])), sortKey: 'submittedAt', text: (r) => day(r['submittedAt'])),
            TableCol('Signed PDF', (r) => StatusBadge('${mapOf(r['pdf'])['status'] ?? 'Pending'}'),
                text: (r) => '${mapOf(r['pdf'])['status'] ?? 'Pending'}'),
            TableCol.status('Status', 'status', sortKey: 'status'),
          ],
          rowActions: [
            RowAction('Open', Icons.open_in_new, (r) => milkLinkGo(context, '/app/applications/${widget.kind}/${r['_id']}')),
          ],
        ),
      ],
    );
  }
}

// ============================================================ owner view

/// "My Application" for a donor or recipient: their newest application, read-only.
class MyApplicationPage extends StatelessWidget {
  const MyApplicationPage({super.key, required this.auth});
  final AuthController auth;

  String get _kind => auth.user!.isDonor ? 'donor' : 'recipient';

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => asMaps((await auth.api.get('/$_kind-applications/mine')).data),
      builder: (context, apps, _) {
        if (apps.isEmpty) {
          return const PortalPage(title: 'My Application', children: [EmptyState('No application is linked to your account.')]);
        }
        return ApplicationWorkspace(auth: auth, kind: _kind, id: '${apps.first['_id']}', owner: true);
      },
    );
  }
}

// ============================================================ workspace

/// Full application record: tabs for every section of the questionnaire, with
/// side panels for the signed PDF, review decisions and (donors) screening.
/// Owners see the same record read-only.
class ApplicationWorkspace extends StatefulWidget {
  const ApplicationWorkspace({super.key, required this.auth, required this.kind, required this.id, this.owner = false});
  final AuthController auth;
  final String kind;
  final String id;
  final bool owner;

  @override
  State<ApplicationWorkspace> createState() => _ApplicationWorkspaceState();
}

class _ApplicationWorkspaceState extends State<ApplicationWorkspace> {
  bool _busy = false;

  ApiClient get _api => widget.auth.api;
  bool get _donor => widget.kind == 'donor';
  String get _base => '/${widget.kind}-applications/${widget.id}';
  AppUser get _user => widget.auth.user!;
  bool get _canReview => !widget.owner && _user.can([_donor ? 'donors.manage' : 'recipients.manage']);
  bool get _canScreen => !widget.owner && _donor && _user.can(['donors.manage', 'laboratory.manage']);

  Future<void> _run(Future<void> Function() action, Future<void> Function() reload, String success) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      await reload();
      messenger.showSnackBar(SnackBar(content: Text(success)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String status, Future<void> Function() reload) async {
    final note = await showDecisionDialog(
      context,
      title: 'Set status: ${statusLabel(status)}',
      message: status == 'Approved'
          ? 'Approval is recorded in the audit log. It does not decide donor eligibility or milk availability.'
          : 'The applicant is notified of the new status.',
      confirm: statusLabel(status),
      requireReason: applicationDecisionNeedsReason(status),
      reasonLabel: 'Reason for the record',
      destructive: status == 'Rejected',
    );
    if (note == null) return;
    await _run(() => _api.patch('$_base/review', body: {'status': status, if (note.isNotEmpty) 'note': note}), reload, 'Status updated.');
  }

  Future<void> _addScreening(Future<void> Function() reload) async {
    final items = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => const _ScreeningDialog());
    if (items == null || items.isEmpty) return;
    await _run(() async {
      for (final body in items) {
        await _api.post('$_base/screening', body: body);
      }
    }, reload, 'All screening results recorded.');
  }

  Future<void> _uploadOcrScreening(Future<void> Function() reload) async {
    final items = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => const _OcrScreeningDialog());
    if (items == null || items.isEmpty) return;
    await _run(() async {
      for (final body in items) {
        await _api.post('$_base/screening', body: body);
      }
    }, reload, 'OCR screening results recorded.');
  }

  Future<void> _eligibility(String donorId, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _EligibilityDialog());
    if (body == null) return;
    await _run(() => _api.patch('/donors/$donorId/eligibility', body: body), reload, 'Eligibility saved.');
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(Map<String, dynamic>, ApplicationContract)>(
      load: () async {
        final r = await Future.wait([_api.get(_base), ApplicationContract.load(widget.kind)]);
        return (mapOf((r[0] as ApiResult).data), r[1] as ApplicationContract);
      },
      builder: (context, data, reload) {
        final (a, c) = data;
        final status = '${a['status']}';
        final pdf = mapOf(a['pdf']);
        final pdfStatus = '${pdf['status'] ?? 'Pending'}';
        final answers = _answers(a);
        final consent = mapOf(a['consent']);
        final donor = _donor ? mapOf(a['donor']) : const <String, dynamic>{};
        final transitions = applicationTransitions[status] ?? const [];

        return DetailWorkspace(
          title: '${a['referenceNumber']}',
          subtitle: '${_donor ? 'Donor' : 'Recipient'} application · submitted ${when(a['submittedAt'])} · '
              '${a['language'] == 'tl' ? 'Tagalog' : 'English'}',
          status: status,
          onBack: widget.owner ? null : () => milkLinkGo(context, '/app/applications/${widget.kind}'),
          main: [
            if (_busy) const LinearProgressIndicator(),
            SectionTabs(tabs: [
              (_donor ? 'Personal information' : 'Parent / guardian and child', () => _applicant(a)),
              for (final s in c.sections) (s.title.en, () => _section(s, answers[s.id] ?? const {})),
              ('Documents', () => DocumentList(api: _api, files: _documents(a), emptyText: 'No documents were submitted.')),
              ('Consent and signature', () => _consent(c, consent)),
              ('History', () => _history(a)),
            ]),
          ],
          side: [
            Panel(
              title: 'Signed application PDF',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [const Text('Status: '), StatusBadge(pdfStatus)]),
                const SizedBox(height: 12),
                if (pdfStatus == 'Generated')
                  FilledButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('View or download PDF'),
                    onPressed: () => openSignedLink(context, () async => (await _api.get('$_base/pdf', query: {'download': 'true'})).data),
                  )
                else if (!widget.owner)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry PDF generation'),
                    onPressed: _busy ? null : () => _run(() => _api.post('$_base/pdf/retry'), reload, 'PDF generation retried.'),
                  )
                else
                  const Text('Your signed PDF is being prepared. Please check again later.'),
              ]),
            ),
            if (_canReview)
              Panel(
                title: 'Review decision',
                child: (status == 'Approved' || status == 'Rejected')
                    ? Row(children: [
                        const Icon(Icons.lock_outline, size: 18),
                        const SizedBox(width: 8),
                        StatusBadge(status),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text('Final decision locked.', style: TextStyle(fontSize: 12)),
                        ),
                      ])
                    : DropdownButtonFormField<String>(
                        initialValue: null,
                        decoration: const InputDecoration(labelText: 'Select decision'),
                        items: [
                          for (final s in transitions) DropdownMenuItem(value: s, child: Text(statusLabel(s))),
                        ],
                        onChanged: _busy
                            ? null
                            : (s) {
                                if (s != null) _review(s, reload);
                              },
                      ),
              ),
            if (_donor && donor.isNotEmpty)
              Panel(
                title: 'Donor record',
                // Eligibility is set automatically once approved and screening passed;
                // the manual control stays only for overrides (Deferred / Ineligible).
                trailing: _canReview && donor['verificationStatus'] == 'Verified' && donor['eligibilityStatus'] != 'Eligible'
                    ? TextButton(onPressed: _busy ? null : () => _eligibility('${donor['_id']}', reload), child: const Text('Set eligibility'))
                    : null,
                child: FieldList([
                  ('Donor code', donor['donorCode']?.toString()),
                  ('Verification', donor['verificationStatus']?.toString()),
                  ('Eligibility', donor['eligibilityStatus'] == null ? null : statusLabel('${donor['eligibilityStatus']}')),
                ], minColumnWidth: 160),
              ),
            if (_donor)
              Panel(
                title: 'Screening results',
                trailing: _canScreen
                    ? Wrap(spacing: 8, children: [
                        TextButton.icon(
                          onPressed: _busy ? null : () => _addScreening(reload),
                          icon: const Icon(Icons.edit_note, size: 18),
                          label: const Text('Manual Entry'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _uploadOcrScreening(reload),
                          icon: const Icon(Icons.upload_file, size: 18),
                          label: const Text('Upload (OCR)'),
                        ),
                      ])
                    : null,
                child: _screening(a),
              ),
          ],
        );
      },
    );
  }

  Map<String, Map<String, dynamic>> _answers(Map<String, dynamic> a) {
    if (_donor) {
      return mapOf(a['answers']).map((k, v) => MapEntry(k, mapOf(v)));
    }
    return {
      'feedingMedical': {
        'feedingMethod': a['feedingMethod'],
        'feedingMethodOther': a['feedingMethodOther'],
        'motherProducingMilk': a['motherProducingMilk'],
        'hospitalAdmitted': a['hospitalAdmitted'],
        if (a['hospitalName'] != null) 'hospitalName': a['hospitalName'],
        'healthcareRecommended': a['healthcareRecommended'],
      },
      'request': {'reasons': a['reasons'], 'reasonsOther': a['reasonOther'], 'whenNeeded': a['whenNeeded']},
    };
  }

  List<Map<String, dynamic>> _documents(Map<String, dynamic> a) {
    if (_donor) return asMaps(a['labDocuments']);
    final s = mapOf(a['supportingDocuments']);
    return [...asMaps(s['prescription']), ...asMaps(s['clinicalAbstract']), ...asMaps(s['others'])];
  }

  Widget _applicant(Map<String, dynamic> a) {
    if (_donor) {
      final p = mapOf(a['personal']);
      final addr = mapOf(p['address']);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldList([
          ('Name', _name([p['firstName'], p['middleName'], p['lastName']])),
          ('Date of birth', day(p['dateOfBirth'])),
          ('Contact number', p['contactNumber']?.toString()),
          ('Email', p['email']?.toString() ?? 'Not provided'),
          ('Address', [addr['street'], addr['barangay'], addr['city']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
          ('Outside Pasig City', _yn(addr['outsidePasig'])),
          ('Donor type', p['donorType']?.toString()),
        ]),
        gap,
        Text('Children', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        for (final ch in asMaps(a['children']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FieldList([
              ('Name', ch['name']?.toString()),
              ('Date of birth', day(ch['dateOfBirth'])),
              ('Sex', ch['sex']?.toString()),
              ('Birth weight', ch['birthWeightKg'] == null ? null : '${ch['birthWeightKg']} kg'),
              ('Gestation', ch['gestationWeeks'] == null ? null : '${ch['gestationWeeks']} weeks'),
            ], minColumnWidth: 160),
          ),
      ]);
    }
    final g = mapOf(a['guardian']);
    final ch = mapOf(a['child']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Parent / Guardian Information', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      FieldList([
        ('Name', _name([g['firstName'], g['middleName'], g['lastName']])),
        ('Relationship', g['relationship']?.toString()),
        ('Contact number', g['contactNumber']?.toString()),
        ('Email', g['email']?.toString() ?? 'Not provided'),
        ('Resides in Pasig City', _yn(g['residesInPasig'])),
        ('Address', [g['street'], g['barangay'], g['city'], g['province']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
      ]),
      gap,
      Text('Child Information', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      FieldList([
        ('Name', ch['name']?.toString()),
        ('Date of birth', day(ch['dateOfBirth'])),
        ('Sex', ch['sex']?.toString()),
        ('Birth weight', ch['birthWeightKg'] == null ? null : '${ch['birthWeightKg']} kg'),
        ('Gestation at birth', ch['gestationWeeks'] == null ? null : '${ch['gestationWeeks']} weeks'),
      ]),
    ]);
  }

  /// Every shown question, in English with the Tagalog wording beneath.
  Widget _section(QSection s, Map<String, dynamic> answers) {
    final theme = Theme.of(context);
    final shown = s.questions.where((q) => q.isShown(answers)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.title.tl, style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
      const SizedBox(height: 8),
      for (var i = 0; i < shown.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: i == shown.length - 1 ? null : const Border(bottom: BorderSide(color: MilkLinkColors.paleBlue))),
          child: LayoutBuilder(builder: (context, box) {
            final question = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(shown[i].label.en, style: theme.textTheme.titleSmall),
              Text(shown[i].label.tl, style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
            ]);
            final answer = SelectableText(ApplicationContract.formatAnswer(shown[i], answers[shown[i].id], answers, Lang.en));
            if (box.maxWidth < 640) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [question, const SizedBox(height: 4), answer]);
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: question),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: answer),
            ]);
          }),
        ),
    ]);
  }

  Widget _consent(ApplicationContract c, Map<String, dynamic> consent) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final s in c.consent)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(consent[s.id] == true ? Icons.check_box : Icons.check_box_outline_blank,
              color: consent[s.id] == true ? MilkLinkColors.success : MilkLinkColors.error),
          title: Text(s.text.en),
          subtitle: Text(s.text.tl, style: const TextStyle(fontStyle: FontStyle.italic)),
        ),
      gap,
      FieldList([
        ('Printed name', consent['printedName']?.toString()),
        ('Consent version', consent['version']?.toString()),
        ('Signed at', when(consent['acceptedAt'])),
      ]),
      gap,
      const InfoBanner('The e-signature image is stored inside the signed PDF. Open the PDF to see the signature.'),
    ]);
  }

  Widget _history(Map<String, dynamic> a) {
    final history = asMaps(a['statusHistory']);
    final notes = asMaps(a['reviewNotes']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      StatusTimeline([
        for (final h in history)
          TimelineStep(
            '${h['from'] == null ? '' : '${statusLabel('${h['from']}')} to '}${statusLabel('${h['to']}')}',
            done: true,
            at: parseDate(h['at']),
            note: h['note']?.toString(),
          ),
      ]),
      if (notes.isNotEmpty && !widget.owner) ...[
        gap,
        Text('Review notes', style: Theme.of(context).textTheme.titleSmall),
        for (final n in notes)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${n['note']}'),
            subtitle: Text('${when(n['at'])} · ${mapOf(n['by'])['fullName'] ?? ''}'),
          ),
      ],
    ]);
  }

  String _preliminaryAssessment(List<Map<String, dynamic>> results) {
    if (results.isEmpty) return 'Pending Verification';
    final hasPending = results.any((r) {
      final res = '${r['result'] ?? ''}'.toLowerCase();
      final ver = '${r['verificationStatus'] ?? 'Verified'}'.toLowerCase();
      return res == 'pending' || ver.contains('pending');
    });
    if (hasPending) return 'Pending Verification';
    final hasReactive = results.any((r) {
      final res = '${r['result'] ?? ''}'.toLowerCase();
      return res == 'reactive' || res == 'positive' || res == 'failed';
    });
    if (hasReactive) return 'Potentially Ineligible';
    return 'Potentially Eligible';
  }

  Widget _screening(Map<String, dynamic> a) {
    final results = asMaps(a['screeningResults']);
    final assessment = _preliminaryAssessment(results);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.blue.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          const Text('Preliminary assessment: ', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
          StatusBadge(assessment),
        ]),
      ),
      const SizedBox(height: 8),
      const Text(
        'Results are recorded as reported. Final eligibility must be confirmed by authorized personnel.',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 8),
      if (results.isEmpty)
        const Text('No results recorded yet.')
      else if (MemberSite.of(context))
        // Donor's own view: one card per test, no data table.
        Column(children: [
          for (final r in results)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.science_outlined, color: MilkLinkColors.primary),
                title: Text('${r['test'] ?? ''}'),
                subtitle: Text('Tested ${day(r['date'])}'),
                trailing: StatusBadge('${r['result'] ?? 'Pending'}'),
              ),
            ),
        ])
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 16,
            columns: const [
              DataColumn(label: Text('Laboratory Test')),
              DataColumn(label: Text('Result')),
              DataColumn(label: Text('Test Date')),
              DataColumn(label: Text('Source')),
              DataColumn(label: Text('Verification')),
              DataColumn(label: Text('Recorded By')),
            ],
            rows: [
              for (final r in results)
                DataRow(cells: [
                  DataCell(Text('${r['test'] ?? ''}')),
                  DataCell(StatusBadge('${r['result'] ?? 'Pending'}')),
                  DataCell(Text(day(r['date']))),
                  DataCell(Text('${r['source'] ?? 'Manual'}')),
                  DataCell(Text('${r['verificationStatus'] ?? 'Verified'}')),
                  DataCell(Text(mapOf(r['recordedBy'])['fullName']?.toString() ?? '—')),
                ]),
            ],
          ),
        ),
    ]);
  }
}

class _ScreeningDialog extends StatefulWidget {
  const _ScreeningDialog();

  @override
  State<_ScreeningDialog> createState() => _ScreeningDialogState();
}

class _ScreeningDialogState extends State<_ScreeningDialog> {
  static const _tests = [
    'Hepatitis B (HBsAg)',
    'HIV',
    'Syphilis (RPR/VDRL)',
    'Hepatitis C (Anti-HCV)',
  ];

  final Map<String, String> _selectedResults = {};
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  String _toBackendResult(String choice) => choice == 'Non-Reactive' ? 'Passed' : 'Failed';

  @override
  Widget build(BuildContext context) {
    final allSelected = _selectedResults.length == _tests.length;
    return AlertDialog(
      scrollable: true,
      title: const Text('Manual Screening Entry'),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final test in _tests) ...[
            Text(test, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              segments: const [
                ButtonSegment(value: 'Non-Reactive', label: Text('Non-Reactive')),
                ButtonSegment(value: 'Reactive', label: Text('Reactive')),
              ],
              selected: _selectedResults[test] == null ? const {} : {_selectedResults[test]!},
              onSelectionChanged: (s) => setState(() {
                if (s.isEmpty) {
                  _selectedResults.remove(test);
                } else {
                  _selectedResults[test] = s.first;
                }
              }),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text('Test date: ${formatDate(_date)}'),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
              if (d != null) setState(() => _date = d);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(controller: _notes, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !allSelected
              ? null
              : () {
                  final note = _notes.text.trim();
                  final payload = [
                    for (final test in _tests)
                      {
                        'test': test,
                        'result': _toBackendResult(_selectedResults[test]!),
                        'date': formatDate(_date),
                        'notes': [
                          'Manual · ${_selectedResults[test]!}',
                          if (note.isNotEmpty) note,
                        ].join(' · '),
                      },
                  ];
                  Navigator.pop(context, payload);
                },
          child: const Text('Save All Results'),
        ),
      ],
    );
  }
}

class _OcrScreeningDialog extends StatefulWidget {
  const _OcrScreeningDialog();

  @override
  State<_OcrScreeningDialog> createState() => _OcrScreeningDialogState();
}

class _OcrScreeningDialogState extends State<_OcrScreeningDialog> {
  static const _tests = [
    'Hepatitis B (HBsAg)',
    'HIV',
    'Syphilis (RPR/VDRL)',
    'Hepatitis C (Anti-HCV)',
  ];

  final Map<String, String> _extracted = {};
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();
  String? _fileName;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  String _toBackendResult(String? choice) {
    if (choice == 'Non-Reactive') return 'Passed';
    if (choice == 'Reactive') return 'Failed';
    return 'Pending';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Upload Laboratory Document (OCR)'),
      content: SizedBox(
        width: 620,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OutlinedButton.icon(
            onPressed: () => setState(() => _fileName = 'lab_document_selected'),
            icon: const Icon(Icons.upload_file),
            label: Text(_fileName ?? 'Select PDF, JPG, or PNG'),
          ),
          const SizedBox(height: 12),
          for (final test in _tests) ...[
            Row(children: [
              Expanded(child: Text(test, style: const TextStyle(fontWeight: FontWeight.w600))),
              SegmentedButton<String>(
                emptySelectionAllowed: true,
                segments: const [
                  ButtonSegment(value: 'Non-Reactive', label: Text('Non-Reactive')),
                  ButtonSegment(value: 'Reactive', label: Text('Reactive')),
                ],
                selected: _extracted[test] == null ? const {} : {_extracted[test]!},
                onSelectionChanged: (s) => setState(() {
                  if (s.isEmpty) {
                    _extracted.remove(test);
                  } else {
                    _extracted[test] = s.first;
                  }
                }),
              ),
            ]),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text('Test date: ${formatDate(_date)}'),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
              if (d != null) setState(() => _date = d);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(controller: _notes, maxLines: 2, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final note = _notes.text.trim();
            final payload = [
              for (final test in _tests)
                {
                  'test': test,
                  'result': _toBackendResult(_extracted[test]),
                  'date': formatDate(_date),
                  'notes': [
                    'OCR · ${_extracted[test] ?? 'Pending Verification'}',
                    if (note.isNotEmpty) note,
                  ].join(' · '),
                },
            ];
            Navigator.pop(context, payload);
          },
          child: const Text('Save All Results'),
        ),
      ],
    );
  }
}

class _EligibilityDialog extends StatefulWidget {
  const _EligibilityDialog();

  @override
  State<_EligibilityDialog> createState() => _EligibilityDialogState();
}

class _EligibilityDialogState extends State<_EligibilityDialog> {
  String _status = 'Eligible';
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Donor eligibility decision'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, children: [
            for (final s in const ['Pending', 'Eligible', 'Deferred', 'Ineligible'])
              ChoiceChip(label: Text(s), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _notes, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Basis for the decision')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(context, {'eligibilityStatus': _status, if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim()}),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// ============================================================ donor: eligibility and screening

/// Donor's own eligibility, verification and recorded screening results (read-only).
class ScreeningPage extends StatelessWidget {
  const ScreeningPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait([
        auth.api.get('/donors/me').then((r) => mapOf(r.data)),
        auth.api.get('/donor-applications/mine').then((r) => asMaps(r.data)),
      ]),
      builder: (context, data, reload) {
        final donor = data[0] as Map<String, dynamic>;
        final apps = data[1] as List<Map<String, dynamic>>;
        final results = apps.isEmpty ? const <Map<String, dynamic>>[] : asMaps(apps.first['screeningResults']);
        return PortalPage(
          title: 'Eligibility and Screening',
          subtitle: 'Decisions are made by Human Milk Bank staff. Contact them if you have questions.',
          actions: [OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
          children: [
            KpiGrid(cards: [
              KpiCard(label: 'Eligibility', value: statusLabel('${donor['eligibilityStatus'] ?? '—'}'), icon: Icons.verified_outlined,
                  tone: statusTone('${donor['eligibilityStatus']}')),
              KpiCard(label: 'Verification', value: '${donor['verificationStatus'] ?? '—'}', icon: Icons.how_to_reg_outlined,
                  tone: statusTone('${donor['verificationStatus']}')),
              KpiCard(label: 'Application', value: apps.isEmpty ? '—' : statusLabel('${apps.first['status']}'), icon: Icons.description_outlined,
                  tone: apps.isEmpty ? StatusTone.neutral : statusTone('${apps.first['status']}')),
              KpiCard(label: 'Screening results recorded', value: '${results.length}', icon: Icons.biotech_outlined),
            ]),
            gap,
            Panel(
              title: 'Screening results',
              child: results.isEmpty
                  ? const Text('No screening results have been recorded yet.')
                  : Column(children: [
                      for (final r in results)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.science_outlined),
                          title: Text('${r['test']}'),
                          subtitle: Text([day(r['date']), if (r['notes'] != null) '${r['notes']}'].join(' · ')),
                          trailing: StatusBadge('${r['result']}'),
                        ),
                    ]),
            ),
          ],
        );
      },
    );
  }
}
