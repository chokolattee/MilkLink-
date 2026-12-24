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
  bool get _canReview => !widget.owner && _user.canDo(_donor ? 'donor-applications' : 'recipient-applications', 'review');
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

  /// Recipient approval: the milk requirement assessment comes first. Approving
  /// saves it, approves the application and creates the Pending milk request.
  Future<void> _approveRecipient(Map<String, dynamic> a, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MilkAssessmentDialog(api: _api, application: a, documents: _documents(a)),
    );
    if (body == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = mapOf((await _api.patch('$_base/review', body: body)).data);
      final req = mapOf(r['generatedRequest']);
      await reload();
      messenger.showSnackBar(SnackBar(
        content: Text(req.isEmpty ? 'Application approved.' : 'Application approved. Milk request ${req['requestNumber']} was created.'),
        action: req.isEmpty ? null : SnackBarAction(label: 'Open request', onPressed: () => milkLinkGo(context, '/app/requests/${req['_id']}')),
      ));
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

  /// Laboratory results are encoded manually by staff (OCR extraction was
  /// removed). The dialog uploads the lab document, collects the results and
  /// shows a review step before anything is saved.
  Future<void> _addScreening(Future<void> Function() reload) async {
    final items = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => _ScreeningDialog(api: _api, base: _base));
    if (items == null || items.isEmpty) return;
    await _run(() async {
      for (final body in items) {
        await _api.post('$_base/screening', body: body);
      }
    }, reload, 'Laboratory results recorded.');
  }

  /// Staff correct one encoded result. The reason, account and time are kept.
  Future<void> _correctScreening(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ScreeningCorrectionDialog(api: _api, base: _base, result: r));
    if (body == null) return;
    await _run(() => _api.patch('$_base/screening/${r['_id']}', body: body), reload, 'Laboratory result corrected.');
  }

  Future<void> _eligibility(String donorId, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const ScreeningDecisionDialog());
    if (body == null) return;
    await _run(() => _api.patch('/donors/$donorId/eligibility', body: body), reload, 'Screening decision saved.');
  }

  /// First-time recipient documents: Clinical Abstract, Prescription and
  /// Counseling Documentation. The applicant or staff upload; reviewers verify.
  /// The server blocks approval and dispensing until all three are Verified.
  Widget _requirements(Map<String, dynamic> a, Future<void> Function() reload) {
    if (a['isFirstTime'] == false) {
      return const Text('This child had an approved application before. The current assessment and documentation rules apply.');
    }
    final req = mapOf(a['requirements']);
    final missing = missingRequirements(a);
    final open = !['Approved', 'Rejected'].contains('${a['status']}');
    final canUpload = open && (widget.owner || _canReview);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (missing.isNotEmpty && open)
        InfoBanner('Approval and dispensing stay blocked until these are verified: ${missing.join(', ')}.', icon: Icons.rule_outlined),
      for (final e in recipientRequirementLabels.entries) ...[
        const SizedBox(height: 8),
        Builder(builder: (context) {
          final r = mapOf(req[e.key]);
          final status = '${r['status'] ?? 'Missing'}';
          final files = asMaps(r['files']);
          final verifiedBy = mapOf(r['verifiedBy'])['fullName'];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
              StatusBadge(status),
            ]),
            if (files.isNotEmpty) DocumentList(api: _api, files: files, emptyText: ''),
            if (verifiedBy != null) Text('${status == 'Rejected' ? 'Not accepted' : 'Verified'} by $verifiedBy · ${when(r['verifiedAt'])}', style: Theme.of(context).textTheme.bodySmall),
            if ('${r['remarks'] ?? ''}'.isNotEmpty) Text('Remarks: ${r['remarks']}', style: Theme.of(context).textTheme.bodySmall),
            Wrap(spacing: 8, children: [
              if (canUpload && status != 'Verified')
                TextButton.icon(
                  onPressed: _busy ? null : () => _uploadRequirement(e.key, reload),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Upload'),
                ),
              if (open && _canReview && files.isNotEmpty && status != 'Verified')
                TextButton.icon(
                  onPressed: _busy ? null : () => _verifyRequirement(e.key, 'Verified', reload),
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Verify'),
                ),
              if (open && _canReview && files.isNotEmpty && status != 'Rejected')
                TextButton.icon(
                  onPressed: _busy ? null : () => _verifyRequirement(e.key, 'Rejected', reload),
                  icon: const Icon(Icons.block, size: 18),
                  label: const Text('Not accepted'),
                ),
            ]),
          ]);
        }),
      ],
    ]);
  }

  Future<void> _uploadRequirement(String type, Future<void> Function() reload) async {
    final file = await pickDocument(context);
    if (file == null) return;
    await _run(() => _api.multipart('$_base/requirements/$type', fields: const {}, files: [file]), reload, 'Document uploaded.');
  }

  Future<void> _verifyRequirement(String type, String status, Future<void> Function() reload) async {
    final remarks = await showDecisionDialog(
      context,
      title: status == 'Verified' ? 'Verify ${recipientRequirementLabels[type]}' : 'Not accepted: ${recipientRequirementLabels[type]}',
      message: status == 'Verified' ? 'Confirm the document meets the milk bank requirements.' : 'The applicant is told the document was not accepted.',
      confirm: status == 'Verified' ? 'Verify' : 'Not accepted',
      requireReason: status == 'Rejected',
      reasonLabel: 'Remarks',
      destructive: status == 'Rejected',
    );
    if (remarks == null) return;
    await _run(() => _api.patch('$_base/requirements/$type', body: {'status': status, if (remarks.isNotEmpty) 'remarks': remarks}), reload,
        status == 'Verified' ? 'Document verified.' : 'Document marked not accepted.');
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
                                if (s == 'Approved' && !_donor) {
                                  _approveRecipient(a, reload);
                                } else if (s != null) {
                                  _review(s, reload);
                                }
                              },
                      ),
              ),
            if (!_donor && a['generatedRequest'] is Map)
              Panel(
                title: 'Milk request',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text('${a['generatedRequest']['requestNumber']}', style: Theme.of(context).textTheme.titleSmall)),
                    StatusBadge(requestLabel(a['generatedRequest']['status'])),
                  ]),
                  const SizedBox(height: 4),
                  Text('Created when this application was approved · ${ml(a['generatedRequest']['requestedQuantityMl'])}'),
                  if (!widget.owner) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => milkLinkGo(context, '/app/requests/${a['generatedRequest']['_id']}'),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('Open in Milk Requests'),
                    ),
                  ],
                ]),
              ),
            if (_donor && donor.isNotEmpty)
              Panel(
                title: 'Donor record',
                // Qualified is set automatically once approved, screening passed and the
                // child's date of birth is within the postpartum period; staff record
                // every other decision (deferral, disqualification) with remarks.
                trailing: _canReview && donor['verificationStatus'] == 'Verified'
                    ? TextButton(onPressed: _busy ? null : () => _eligibility('${donor['_id']}', reload), child: const Text('Screening decision'))
                    : null,
                child: FieldList([
                  ('Donor code', donor['donorCode']?.toString()),
                  ('Verification', donor['verificationStatus']?.toString()),
                  ('Screening status', donor['eligibilityStatus'] == null ? null : statusLabel('${donor['eligibilityStatus']}')),
                ], minColumnWidth: 160),
              ),
            if (!_donor)
              Panel(
                title: a['isFirstTime'] == false ? 'Returning recipient' : 'First-time recipient requirements',
                child: _requirements(a, reload),
              ),
            if (_donor)
              Panel(
                title: 'Screening results',
                trailing: _canScreen
                    ? TextButton.icon(
                        onPressed: _busy ? null : () => _addScreening(reload),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('Enter laboratory results'),
                      )
                    : null,
                child: _screening(a, reload),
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

  static String _labLine(Map<String, dynamic> r) {
    final s = [r['laboratory'], r['labReference']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
    return s.isEmpty ? '—' : s;
  }

  Widget _screening(Map<String, dynamic> a, Future<void> Function() reload) {
    final results = asMaps(a['screeningResults']);
    final assessment = _preliminaryAssessment(results);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: MilkLinkColors.paleBlue,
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
            columns: [
              const DataColumn(label: Text('Laboratory Test')),
              const DataColumn(label: Text('Result')),
              const DataColumn(label: Text('Test Date')),
              const DataColumn(label: Text('Laboratory / Ref.')),
              const DataColumn(label: Text('Document')),
              const DataColumn(label: Text('Recorded')),
              const DataColumn(label: Text('Last correction')),
              if (_canScreen) const DataColumn(label: Text('')),
            ],
            rows: [
              for (final r in results)
                DataRow(cells: [
                  DataCell(Text('${r['test'] ?? ''}')),
                  DataCell(StatusBadge('${r['result'] ?? 'Pending'}')),
                  DataCell(Text(day(r['date']))),
                  DataCell(Text(_labLine(r))),
                  DataCell(r['document'] is Map
                      ? TextButton.icon(
                          icon: const Icon(Icons.description_outlined, size: 16),
                          label: Text('${mapOf(r['document'])['originalFilename'] ?? 'Open'}', overflow: TextOverflow.ellipsis),
                          onPressed: () => openSignedLink(context, () async => (await _api.get('/files/${mapOf(r['document'])['_id']}/access')).data),
                        )
                      : const Text('—')),
                  DataCell(Text('${mapOf(r['recordedBy'])['fullName'] ?? '—'} · ${when(r['recordedAt'])}')),
                  DataCell(Text(r['updatedAt'] == null
                      ? '—'
                      : '${mapOf(r['updatedBy'])['fullName'] ?? '—'} · ${when(r['updatedAt'])}'
                          '${asMaps(r['edits']).isEmpty ? '' : '\nReason: ${asMaps(r['edits']).last['reason'] ?? ''}'}')),
                  if (_canScreen)
                    DataCell(IconButton(
                      tooltip: 'Correct this result',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: _busy || r['_id'] == null ? null : () => _correctScreening(r, reload),
                    )),
                ]),
            ],
          ),
        ),
    ]);
  }
}

/// Milk Requirement Assessment shown before a recipient application is
/// approved. Staff read the submitted documents and enter the requirement;
/// the dialog returns the review body (status, assessment, note).
class _MilkAssessmentDialog extends StatefulWidget {
  const _MilkAssessmentDialog({required this.api, required this.application, required this.documents});
  final ApiClient api;
  final Map<String, dynamic> application;
  final List<Map<String, dynamic>> documents;

  @override
  State<_MilkAssessmentDialog> createState() => _MilkAssessmentDialogState();
}

class _MilkAssessmentDialogState extends State<_MilkAssessmentDialog> {
  final _form = GlobalKey<FormState>();
  final _volume = TextEditingController();
  final _feedings = TextEditingController();
  final _other = TextEditingController();
  final _daily = TextEditingController();
  final _days = TextEditingController();
  final _notes = TextEditingController();
  String _unit = 'mL';
  String _frequency = 'PerDay';
  bool _attempted = false;

  @override
  void dispose() {
    for (final c in [_volume, _feedings, _other, _daily, _days, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  num? _n(TextEditingController c) => num.tryParse(c.text.trim());

  ({num? dailyMl, num? totalMl}) get _totals => milkAssessmentTotals(
        volume: _n(_volume),
        unit: _unit,
        frequency: _frequency,
        feedingsPerDay: _n(_feedings),
        dailyVolumeMl: _n(_daily),
        days: _n(_days),
      );

  String? _positive(String? v, String what, {num? max, bool integer = false}) {
    final n = num.tryParse((v ?? '').trim());
    if (n == null || n <= 0) return 'Enter $what';
    if (integer && n != n.roundToDouble()) return 'Use a whole number';
    if (max != null && n > max) return 'At most $max';
    return null;
  }

  void _confirm() {
    setState(() => _attempted = true);
    if (!_form.currentState!.validate()) return;
    final daily = _totals.dailyMl;
    if (daily == null || daily > 5000) return;
    Navigator.pop(context, {
      'status': 'Approved',
      'milkAssessment': {
        'volume': _n(_volume),
        'volumeUnit': _unit,
        'frequency': _frequency,
        if (_frequency == 'PerFeeding') 'feedingsPerDay': _n(_feedings),
        if (_frequency == 'Other') 'frequencyOther': _other.text.trim(),
        if (_frequency == 'Other') 'dailyVolumeMl': _n(_daily),
        'durationDays': _n(_days),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      },
      if (_notes.text.trim().isNotEmpty) 'note': _notes.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    final theme = Theme.of(context);
    final tooMuch = (t.dailyMl ?? 0) > 5000;
    return AlertDialog(
      scrollable: true,
      title: Text('Milk Requirement Assessment · ${widget.application['referenceNumber']}'),
      content: SizedBox(
        width: 640,
        child: Form(
          key: _form,
          autovalidateMode: _attempted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
          onChanged: () => setState(() {}),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const InfoBanner('Review the submitted documents, then enter the milk requirement they support. '
                'Approving saves this assessment and creates a Pending milk request.'),
            const SizedBox(height: 8),
            Text('Submitted documents', style: theme.textTheme.titleSmall),
            DocumentList(api: widget.api, files: widget.documents, emptyText: 'No documents were submitted.'),
            const Divider(height: 24),
            FormGrid(maxColumns: 2, minFieldWidth: 220, children: [
              FormSpan(TextFormField(
                controller: _volume,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Required milk volume *'),
                validator: (v) => _positive(v, 'the required volume', max: 100000),
              )),
              FormSpan(DropdownButtonFormField<String>(
                initialValue: _unit,
                decoration: const InputDecoration(labelText: 'Volume unit *'),
                items: const [DropdownMenuItem(value: 'mL', child: Text('mL')), DropdownMenuItem(value: 'L', child: Text('Liters (L)'))],
                onChanged: (v) => setState(() => _unit = v ?? 'mL'),
              )),
              FormSpan(DropdownButtonFormField<String>(
                initialValue: _frequency,
                decoration: const InputDecoration(labelText: 'Frequency *'),
                items: [for (final e in milkFrequencyLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _frequency = v ?? 'PerDay'),
              )),
              FormSpan(TextFormField(
                controller: _days,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Number of days *'),
                validator: (v) => _positive(v, 'the number of days', max: 90, integer: true),
              )),
              if (_frequency == 'PerFeeding')
                FormSpan(TextFormField(
                  controller: _feedings,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Feedings per day *'),
                  validator: (v) => _positive(v, 'the feedings per day', max: 24, integer: true),
                )),
              if (_frequency == 'Other') ...[
                FormSpan(TextFormField(
                  controller: _other,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Specify the frequency *'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Specify the frequency' : null,
                )),
                FormSpan(TextFormField(
                  controller: _daily,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Equivalent volume per day (mL) *'),
                  validator: (v) => _positive(v, 'the volume per day', max: 5000),
                )),
              ],
              FormSpan(
                TextFormField(
                  controller: _notes,
                  maxLength: 2000,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Assessment notes (optional)', alignLabelWithHint: true),
                ),
                span: 2,
              ),
            ]),
            InfoBanner(
              t.totalMl == null
                  ? 'Total estimated requirement: enter the volume, frequency and number of days.'
                  : 'Total estimated requirement: ${formatMl(t.totalMl)} (${formatMl(t.dailyMl)} a day × ${_n(_days)} days)',
              icon: Icons.calculate_outlined,
            ),
            if (tooMuch) const ErrorBanner('The daily requirement cannot be more than 5000 mL.'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton.icon(onPressed: _confirm, icon: const Icon(Icons.check), label: const Text('Confirm and approve')),
      ],
    );
  }
}

/// Manual entry of laboratory results by authorized staff (OCR extraction was
/// removed). Staff attach the laboratory document for reference, encode each
/// result, then review everything before saving.
class _ScreeningDialog extends StatefulWidget {
  const _ScreeningDialog({required this.api, required this.base});
  final ApiClient api;
  final String base;

  @override
  State<_ScreeningDialog> createState() => _ScreeningDialogState();
}

class _ScreeningDialogState extends State<_ScreeningDialog> {
  // The Hepatitis fields were removed from the MilkLink screening form at the
  // milk bank's request. This changes only the form: the milk bank's approved
  // clinical protocol still decides which tests are required.
  static const _tests = screeningFormTests;

  final Map<String, String> _selectedResults = {};
  final _notes = TextEditingController();
  final _laboratory = TextEditingController();
  final _reference = TextEditingController();
  DateTime _date = DateTime.now();

  /// Uploaded laboratory document ({_id, originalFilename}), kept for verification.
  Map<String, dynamic>? _document;
  bool _uploading = false;
  bool _reviewing = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    _laboratory.dispose();
    _reference.dispose();
    super.dispose();
  }

  String _toBackendResult(String choice) => choice == 'Non-Reactive' ? 'Passed' : 'Failed';

  String? get _validation {
    if (_laboratory.text.trim().isEmpty) return 'Enter the laboratory name.';
    final missing = _tests.where((t) => _selectedResults[t] == null).toList();
    if (missing.isNotEmpty) return 'Select a result for: ${missing.join(', ')}.';
    return null;
  }

  Future<void> _upload() async {
    final file = await pickDocument(context);
    if (file == null) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final r = await widget.api.multipart('${widget.base}/screening/document', fields: const {}, files: [file]);
      if (mounted) setState(() => _document = mapOf(r.data));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  List<Map<String, dynamic>> _payload() {
    final note = _notes.text.trim();
    return [
      for (final test in _tests)
        {
          'test': test,
          'result': _toBackendResult(_selectedResults[test]!),
          'date': formatDate(_date),
          'laboratory': _laboratory.text.trim(),
          if (_reference.text.trim().isNotEmpty) 'labReference': _reference.text.trim(),
          if (_document != null) 'documentId': _document!['_id'],
          'notes': ['Manual entry · ${_selectedResults[test]!}', if (note.isNotEmpty) note].join(' · '),
        },
    ];
  }

  Widget _form() {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const InfoBanner('Encode the results exactly as written on the laboratory document. Nothing is read from the file automatically.'),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _uploading ? null : _upload,
        icon: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.attach_file),
        label: Text(_document == null ? 'Attach laboratory document (PDF, JPG or PNG)' : 'Attached: ${_document!['originalFilename'] ?? 'document'} (replace)'),
      ),
      const SizedBox(height: 12),
      TextField(controller: _laboratory, maxLength: 150, decoration: const InputDecoration(labelText: 'Laboratory *'), onChanged: (_) => setState(() {})),
      TextField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Laboratory reference / control no. (optional)')),
      for (final test in _tests) ...[
        Text('$test *', style: const TextStyle(fontWeight: FontWeight.w600)),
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
    ]);
  }

  /// Read-back of everything that will be saved, so staff can correct it first.
  Widget _review() {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const InfoBanner('Check every value against the laboratory document. Go back to correct anything before saving.', icon: Icons.fact_check_outlined),
      const SizedBox(height: 12),
      FieldList([
        ('Laboratory', _laboratory.text.trim()),
        ('Reference', _reference.text.trim().isEmpty ? null : _reference.text.trim()),
        ('Test date', formatDate(_date)),
        ('Document', _document == null ? 'Not attached' : '${_document!['originalFilename'] ?? 'Attached'}'),
        for (final t in _tests) (t, _selectedResults[t]),
        ('Remarks', _notes.text.trim().isEmpty ? null : _notes.text.trim()),
      ], minColumnWidth: 200),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final invalid = _validation;
    return AlertDialog(
      scrollable: true,
      title: Text(_reviewing ? 'Review laboratory results' : 'Enter laboratory results'),
      content: SizedBox(
        width: 580,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
          _reviewing ? _review() : _form(),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (_reviewing) ...[
          OutlinedButton(onPressed: () => setState(() => _reviewing = false), child: const Text('Back to edit')),
          FilledButton(onPressed: () => Navigator.pop(context, _payload()), child: const Text('Confirm and save')),
        ] else
          Tooltip(
            message: invalid ?? '',
            child: FilledButton(
              onPressed: invalid != null || _uploading ? null : () => setState(() => _reviewing = true),
              child: const Text('Review'),
            ),
          ),
      ],
    );
  }
}

/// Correction of one manually encoded result. A reason is required; the
/// server keeps the previous values, the staff account and the time.
class _ScreeningCorrectionDialog extends StatefulWidget {
  const _ScreeningCorrectionDialog({required this.api, required this.base, required this.result});
  final ApiClient api;
  final String base;
  final Map<String, dynamic> result;

  @override
  State<_ScreeningCorrectionDialog> createState() => _ScreeningCorrectionDialogState();
}

class _ScreeningCorrectionDialogState extends State<_ScreeningCorrectionDialog> {
  late String _result = '${widget.result['result'] ?? 'Pending'}';
  late DateTime _date = parseDate(widget.result['date']) ?? DateTime.now();
  late final _laboratory = TextEditingController(text: '${widget.result['laboratory'] ?? ''}');
  late final _reference = TextEditingController(text: '${widget.result['labReference'] ?? ''}');
  late final _notes = TextEditingController(text: '${widget.result['notes'] ?? ''}');
  final _reason = TextEditingController();
  Map<String, dynamic>? _document;
  bool _uploading = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_laboratory, _reference, _notes, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _upload() async {
    final file = await pickDocument(context);
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final r = await widget.api.multipart('${widget.base}/screening/document', fields: const {}, files: [file]);
      if (mounted) setState(() => _document = mapOf(r.data));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = mapOf(widget.result['document']);
    final ok = _reason.text.trim().isNotEmpty && _laboratory.text.trim().isNotEmpty;
    return AlertDialog(
      scrollable: true,
      title: Text('Correct ${widget.result['test']}'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
          DropdownButtonFormField<String>(
            initialValue: _result,
            decoration: const InputDecoration(labelText: 'Result *'),
            items: [for (final r in labResults) DropdownMenuItem(value: r, child: Text(statusLabel(r)))],
            onChanged: (v) => setState(() => _result = v ?? _result),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text('Test date: ${formatDate(_date)}'),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
              if (d != null) setState(() => _date = d);
            },
          ),
          TextField(controller: _laboratory, maxLength: 150, decoration: const InputDecoration(labelText: 'Laboratory *'), onChanged: (_) => setState(() {})),
          TextField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Laboratory reference (optional)')),
          OutlinedButton.icon(
            onPressed: _uploading ? null : _upload,
            icon: const Icon(Icons.attach_file),
            label: Text(_document != null
                ? 'New document: ${_document!['originalFilename'] ?? 'attached'}'
                : current.isEmpty
                    ? 'Attach laboratory document'
                    : 'Replace document (${current['originalFilename'] ?? 'attached'})'),
          ),
          const SizedBox(height: 8),
          TextField(controller: _notes, maxLength: 1000, maxLines: 2, decoration: const InputDecoration(labelText: 'Remarks')),
          TextField(
            controller: _reason,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Reason for the correction *'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok || _uploading
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'result': _result,
                    'date': formatDate(_date),
                    'laboratory': _laboratory.text.trim(),
                    'labReference': _reference.text.trim(),
                    'notes': _notes.text.trim(),
                    if (_document != null) 'documentId': _document!['_id'],
                    'reason': _reason.text.trim(),
                  }),
          child: const Text('Save correction'),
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
              KpiCard(label: 'Screening status', value: statusLabel('${donor['eligibilityStatus'] ?? '—'}'), icon: Icons.verified_outlined,
                  tone: statusTone('${donor['eligibilityStatus']}')),
              KpiCard(label: 'Verification', value: '${donor['verificationStatus'] ?? '—'}', icon: Icons.how_to_reg_outlined,
                  tone: statusTone('${donor['verificationStatus']}')),
              KpiCard(label: 'Application', value: apps.isEmpty ? '—' : statusLabel('${apps.first['status']}'), icon: Icons.description_outlined,
                  tone: apps.isEmpty ? StatusTone.neutral : statusTone('${apps.first['status']}')),
              KpiCard(label: 'Screening results recorded', value: '${results.length}', icon: Icons.biotech_outlined),
            ]),
            gap,
            ScreeningDecisionPanel(donor: donor),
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
