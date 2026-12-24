import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';

String _name(List<dynamic> parts) => parts.where((x) => x != null && '$x'.isNotEmpty).join(' ');
String? _yn(dynamic v) => v == null ? null : (v == true ? 'Yes' : 'No');

/// "My Application" for a donor or recipient: their newest application,
/// read-only. Each questionnaire section opens on tap, in English with the
/// Tagalog wording beneath. The signed PDF opens through a fresh signed link.
class MyApplicationMobile extends StatelessWidget {
  const MyApplicationMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) =>
      ApplicationDetailMobile(auth: auth, kind: auth.user!.isDonor ? 'donor' : 'recipient');
}

/// One application. Without [id] it shows the signed-in owner's newest
/// application, read-only. With [id] (staff), it adds the review decisions,
/// PDF retry, review notes and, for donors, screening results and eligibility.
class ApplicationDetailMobile extends StatefulWidget {
  const ApplicationDetailMobile({super.key, required this.auth, required this.kind, this.id});
  final AuthController auth;
  final String kind;
  final String? id;

  @override
  State<ApplicationDetailMobile> createState() => _ApplicationDetailMobileState();
}

class _ApplicationDetailMobileState extends State<ApplicationDetailMobile> {
  bool _busy = false;

  AuthController get auth => widget.auth;
  String get _kind => widget.kind;
  bool get _donor => _kind == 'donor';
  bool get _owner => widget.id == null;
  bool get _canReview => !_owner && auth.user!.canDo(_donor ? 'donor-applications' : 'recipient-applications', 'review');
  bool get _canScreen => !_owner && _donor && auth.user!.can(['donors.manage', 'laboratory.manage']);

  Future<void> _run(Future<void> Function() call, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    await runAction(context, call, done, reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  /// Recipient approval: the milk requirement assessment comes first. Approving
  /// saves it, approves the application and creates the Pending milk request.
  Future<void> _approveRecipient(String base, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
        context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _MilkAssessmentSheet());
    if (body == null) return;
    await _run(() => auth.api.patch('$base/review', body: body), 'Application approved. A milk request was created.', reload);
  }

  Future<void> _review(String base, String status, Future<void> Function() reload) async {
    if (status == 'Approved' && !_donor) return _approveRecipient(base, reload);
    final needsReason = applicationDecisionNeedsReason(status);
    final note = await showReasonSheet(
      context,
      title: 'Set status: ${statusLabel(status)}',
      message: status == 'Approved'
          ? 'Approval is recorded in the audit log. It does not decide donor eligibility or milk availability.'
          : 'The applicant is notified of the new status.',
      confirm: statusLabel(status),
      label: 'Reason for the record',
      required: needsReason,
      destructive: status == 'Rejected',
    );
    if (note == null) return;
    await _run(() => auth.api.patch('$base/review', body: {'status': status, if (note.isNotEmpty) 'note': note}), 'Status updated.', reload);
  }

  Future<void> _addScreening(String base, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
        context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _ScreeningSheet(api: auth.api, base: base));
    if (body != null) await _run(() => auth.api.post('$base/screening', body: body), 'Screening result recorded.', reload);
  }

  /// Staff correct one encoded result. The reason, account and time are kept by the server.
  Future<void> _correctScreening(String base, Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
        context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _ScreeningCorrectionSheet(api: auth.api, base: base, result: r));
    if (body != null) await _run(() => auth.api.patch('$base/screening/${r['_id']}', body: body), 'Laboratory result corrected.', reload);
  }

  Future<void> _eligibility(String donorId, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
        context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _EligibilitySheet());
    if (body != null) await _run(() => auth.api.patch('/donors/$donorId/eligibility', body: body), 'Eligibility saved.', reload);
  }

  /// First-time recipient documents: Clinical Abstract, Prescription and
  /// Counseling Documentation (same rules as the website). The applicant or
  /// staff upload; reviewers verify. The server blocks approval and dispensing
  /// until all three are Verified.
  Widget _requirements(Map<String, dynamic> a, String base, Future<void> Function() reload) {
    if (a['isFirstTime'] == false) {
      return const Text('This child had an approved application before. The current assessment and documentation rules apply.');
    }
    final req = mapOf(a['requirements']);
    final missing = missingRequirements(a);
    final open = !['Approved', 'Rejected'].contains('${a['status']}');
    final canUpload = open && (_owner || _canReview);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (missing.isNotEmpty && open)
        InfoBanner('Approval and dispensing stay blocked until these are verified: ${missing.join(', ')}.', icon: Icons.rule_outlined),
      for (final e in recipientRequirementLabels.entries)
        Builder(builder: (context) {
          final r = mapOf(req[e.key]);
          final status = '${r['status'] ?? 'Missing'}';
          final files = asMaps(r['files']);
          final verifiedBy = mapOf(r['verifiedBy'])['fullName'];
          final small = Theme.of(context).textTheme.bodySmall;
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
                StatusBadge(status),
              ]),
              if (files.isNotEmpty) DocumentTiles(api: auth.api, files: files, emptyText: ''),
              if (verifiedBy != null)
                Text('${status == 'Rejected' ? 'Not accepted' : 'Verified'} by $verifiedBy · ${when(r['verifiedAt'])}', style: small),
              if ('${r['remarks'] ?? ''}'.isNotEmpty) Text('Remarks: ${r['remarks']}', style: small),
              Wrap(spacing: 8, children: [
                if (canUpload && status != 'Verified')
                  TextButton.icon(
                    onPressed: _busy ? null : () => _uploadRequirement(base, e.key, reload),
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: Text(files.isEmpty ? 'Upload' : 'Upload again'),
                  ),
                if (open && _canReview && files.isNotEmpty && status != 'Verified')
                  TextButton.icon(
                    onPressed: _busy ? null : () => _verifyRequirement(base, e.key, 'Verified', reload),
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Verify'),
                  ),
                if (open && _canReview && files.isNotEmpty && status != 'Rejected')
                  TextButton.icon(
                    onPressed: _busy ? null : () => _verifyRequirement(base, e.key, 'Rejected', reload),
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Not accepted'),
                  ),
              ]),
            ]),
          );
        }),
    ]);
  }

  Future<void> _uploadRequirement(String base, String type, Future<void> Function() reload) async {
    final file = await pickDocument(context);
    if (file == null) return;
    await _run(() => auth.api.multipart('$base/requirements/$type', fields: const {}, files: [file]), 'Document uploaded.', reload);
  }

  Future<void> _verifyRequirement(String base, String type, String status, Future<void> Function() reload) async {
    final verify = status == 'Verified';
    final remarks = await showReasonSheet(
      context,
      title: verify ? 'Verify ${recipientRequirementLabels[type]}' : 'Not accepted: ${recipientRequirementLabels[type]}',
      message: verify ? 'Confirm the document meets the milk bank requirements.' : 'The applicant is told the document was not accepted.',
      confirm: verify ? 'Verify' : 'Not accepted',
      label: 'Remarks',
      required: !verify,
      destructive: !verify,
    );
    if (remarks == null) return;
    await _run(() => auth.api.patch('$base/requirements/$type', body: {'status': status, if (remarks.isNotEmpty) 'remarks': remarks}),
        verify ? 'Document verified.' : 'Document marked not accepted.', reload);
  }

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return MobileAsync<(Map<String, dynamic>?, ApplicationContract?)>(
      load: () async {
        var id = widget.id;
        if (id == null) {
          final apps = asMaps((await api.get('/$_kind-applications/mine')).data);
          if (apps.isEmpty) return (null, null);
          id = '${apps.first['_id']}';
        }
        final r = await Future.wait([api.get('/$_kind-applications/$id'), ApplicationContract.load(_kind)]);
        return (mapOf((r[0] as ApiResult).data), r[1] as ApplicationContract);
      },
      builder: (context, data, reload) {
        final (a, c) = data;
        if (a == null || c == null) return const [EmptyState('No application is linked to your account.')];
        final base = '/$_kind-applications/${a['_id']}';
        final pdfStatus = '${mapOf(a['pdf'])['status'] ?? 'Pending'}';
        final answers = _answers(a);
        final consent = mapOf(a['consent']);
        final transitions = applicationTransitions['${a['status']}'] ?? const <String>[];
        final donor = _donor ? mapOf(a['donor']) : const <String, dynamic>{};
        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${a['referenceNumber']}',
            status: '${a['status']}',
            icon: Icons.description_outlined,
            message: '${_donor ? 'Donor' : 'Recipient'} application · submitted ${when(a['submittedAt'])} · '
                '${a['language'] == 'tl' ? 'Tagalog' : 'English'}',
          ),
          SectionCard(
            title: 'Signed application PDF',
            trailing: StatusBadge(pdfStatus),
            child: pdfStatus == 'Generated'
                ? FilledButton.icon(
                    style: wideButton,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('View or download PDF'),
                    onPressed: () => openSignedLink(context, () async => (await api.get('$base/pdf', query: {'download': 'true'})).data),
                  )
                : _owner
                    ? const Text('Your signed PDF is being prepared. Please check again later.')
                    : OutlinedButton.icon(
                        style: wideOutlined,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry PDF generation'),
                        onPressed: _busy ? null : () => _run(() => api.post('$base/pdf/retry'), 'PDF generation retried.', reload),
                      ),
          ),
          if (_canReview && transitions.isNotEmpty)
            SectionCard(
              title: 'Review decision',
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in transitions)
                  s == 'Approved'
                      ? FilledButton(onPressed: _busy ? null : () => _review(base, s, reload), child: Text(statusLabel(s)))
                      : OutlinedButton(onPressed: _busy ? null : () => _review(base, s, reload), child: Text(statusLabel(s))),
              ]),
            ),
          if (!_donor && a['generatedRequest'] is Map)
            SectionCard(
              title: 'Milk request',
              trailing: StatusBadge(requestLabel(a['generatedRequest']['status'])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${a['generatedRequest']['requestNumber']} · ${ml(a['generatedRequest']['requestedQuantityMl'])}, created on approval'),
                if (!_owner)
                  TextButton(
                    onPressed: () => milkLinkGo(context, '/app/requests/${a['generatedRequest']['_id']}'),
                    child: const Text('Open in Milk Requests'),
                  ),
              ]),
            ),
          if (!_donor)
            SectionCard(
              title: 'Required documents',
              child: _requirements(a, base, reload),
            ),
          if (_donor && !_owner && donor.isNotEmpty)
            SectionCard(
              title: 'Donor record',
              // Staff record the screening decision; the server checks the postpartum
              // date and recorded blood screening before accepting Qualified.
              trailing: _canReview && donor['verificationStatus'] == 'Verified'
                  ? TextButton(onPressed: _busy ? null : () => _eligibility('${donor['_id']}', reload), child: const Text('Screening decision'))
                  : null,
              child: FactList([
                ('Donor code', donor['donorCode']?.toString()),
                ('Verification', donor['verificationStatus']?.toString()),
                ('Screening status', donor['eligibilityStatus'] == null ? null : statusLabel('${donor['eligibilityStatus']}')),
                ('Remarks', (donor['eligibilityNotes'] ?? '').toString().isEmpty ? null : '${donor['eligibilityNotes']}'),
              ]),
            ),
          if (_donor && !_owner)
            SectionCard(
              title: 'Screening results',
              trailing: _canScreen ? TextButton(onPressed: _busy ? null : () => _addScreening(base, reload), child: const Text('Add result')) : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Results are recorded exactly as the laboratory reported them. MilkLink does not interpret them.',
                    style: TextStyle(fontSize: 12)),
                if (asMaps(a['screeningResults']).isEmpty) const Text('No results recorded yet.'),
                for (final r in asMaps(a['screeningResults']))
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${r['test']}'),
                      subtitle: Text([
                        day(r['date']),
                        if ('${r['laboratory'] ?? ''}'.isNotEmpty) '${r['laboratory']}${'${r['labReference'] ?? ''}'.isEmpty ? '' : ' (${r['labReference']})'}',
                        if (r['notes'] != null) '${r['notes']}',
                        if (mapOf(r['recordedBy'])['fullName'] != null) 'by ${mapOf(r['recordedBy'])['fullName']} · ${when(r['recordedAt'])}',
                        if (r['updatedAt'] != null)
                          'corrected by ${mapOf(r['updatedBy'])['fullName'] ?? '—'} · ${when(r['updatedAt'])}'
                              '${asMaps(r['edits']).isEmpty ? '' : ' · reason: ${asMaps(r['edits']).last['reason'] ?? ''}'}',
                      ].join('\n')),
                      trailing: StatusBadge('${r['result']}'),
                    ),
                    if (r['document'] is Map) DocumentTiles(api: api, files: [mapOf(r['document'])], emptyText: ''),
                    if (_canScreen && r['_id'] != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _busy ? null : () => _correctScreening(base, r, reload),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Correct'),
                        ),
                      ),
                    const Divider(height: 1),
                  ]),
              ]),
            ),
          if (!_owner && asMaps(a['reviewNotes']).isNotEmpty)
            _Expand('Review notes', () => Column(children: [
                  for (final n in asMaps(a['reviewNotes']))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${n['note']}'),
                      subtitle: Text('${when(n['at'])} · ${mapOf(n['by'])['fullName'] ?? ''}'),
                    ),
                ])),
          _Expand(_donor ? 'Personal information' : 'Parent / guardian and child', () => _applicant(context, a)),
          for (final s in c.sections) _Expand(s.title.en, () => _section(context, s, answers[s.id] ?? const {}), subtitle: s.title.tl),
          _Expand('Documents', () => DocumentTiles(api: api, files: _documents(a), emptyText: 'No documents were submitted.')),
          _Expand('Consent and signature', () => _consent(c, consent)),
          _Expand('History', () => ProgressTimeline([
                for (final h in asMaps(a['statusHistory']))
                  TimelineStep(
                    '${h['from'] == null ? '' : '${statusLabel('${h['from']}')} to '}${statusLabel('${h['to']}')}',
                    done: true,
                    at: parseDate(h['at']),
                    note: h['note']?.toString(),
                  ),
              ])),
        ];
      },
    );
  }

  Map<String, Map<String, dynamic>> _answers(Map<String, dynamic> a) {
    if (_donor) return mapOf(a['answers']).map((k, v) => MapEntry(k, mapOf(v)));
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

  Widget _applicant(BuildContext context, Map<String, dynamic> a) {
    final title = Theme.of(context).textTheme.titleSmall;
    if (_donor) {
      final p = mapOf(a['personal']);
      final addr = mapOf(p['address']);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FactList([
          ('Name', _name([p['firstName'], p['middleName'], p['lastName']])),
          ('Date of birth', day(p['dateOfBirth'])),
          ('Contact number', p['contactNumber']?.toString()),
          ('Email', p['email']?.toString() ?? 'Not provided'),
          ('Address', [addr['street'], addr['barangay'], addr['city']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
          ('Outside Pasig City', _yn(addr['outsidePasig'])),
          ('Donor type', p['donorType']?.toString()),
        ]),
        for (final ch in asMaps(a['children'])) ...[
          Text('Child', style: title),
          const SizedBox(height: 6),
          FactList([
            ('Name', ch['name']?.toString()),
            ('Date of birth', day(ch['dateOfBirth'])),
            ('Sex', ch['sex']?.toString()),
            ('Birth weight', ch['birthWeightKg'] == null ? null : '${ch['birthWeightKg']} kg'),
            ('Gestation', ch['gestationWeeks'] == null ? null : '${ch['gestationWeeks']} weeks'),
          ]),
        ],
      ]);
    }
    final g = mapOf(a['guardian']);
    final ch = mapOf(a['child']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Parent / Guardian Information', style: title),
      const SizedBox(height: 6),
      FactList([
        ('Name', _name([g['firstName'], g['middleName'], g['lastName']])),
        ('Relationship', g['relationship']?.toString()),
        ('Contact number', g['contactNumber']?.toString()),
        ('Email', g['email']?.toString() ?? 'Not provided'),
        ('Resides in Pasig City', _yn(g['residesInPasig'])),
        ('Address', [g['street'], g['barangay'], g['city'], g['province']].where((x) => x != null && '$x'.isNotEmpty).join(', ')),
      ]),
      Text('Child Information', style: title),
      const SizedBox(height: 6),
      FactList([
        ('Name', ch['name']?.toString()),
        ('Date of birth', day(ch['dateOfBirth'])),
        ('Sex', ch['sex']?.toString()),
        ('Birth weight', ch['birthWeightKg'] == null ? null : '${ch['birthWeightKg']} kg'),
        ('Gestation at birth', ch['gestationWeeks'] == null ? null : '${ch['gestationWeeks']} weeks'),
      ]),
    ]);
  }

  Widget _section(BuildContext context, QSection s, Map<String, dynamic> answers) {
    final theme = Theme.of(context);
    final shown = s.questions.where((q) => q.isShown(answers)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final q in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q.label.en, style: theme.textTheme.titleSmall),
            Text(q.label.tl, style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
            const SizedBox(height: 4),
            SelectableText(ApplicationContract.formatAnswer(q, answers[q.id], answers, Lang.en)),
          ]),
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
      FactList([
        ('Printed name', consent['printedName']?.toString()),
        ('Consent version', consent['version']?.toString()),
        ('Signed at', when(consent['acceptedAt'])),
      ]),
      const InfoBanner('The e-signature image is stored inside the signed PDF. Open the PDF to see the signature.'),
    ]);
  }
}

/// A card that opens to show one part of the application. The content is
/// built only when opened.
class _Expand extends StatelessWidget {
  const _Expand(this.title, this.content, {this.subtitle});
  final String title;
  final String? subtitle;
  final Widget Function() content;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(fontStyle: FontStyle.italic)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Builder(builder: (_) => content())],
      ),
    );
  }
}

Widget _sheet(BuildContext context, String title, List<Widget> children) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      ),
    );

/// Milk Requirement Assessment entered before a recipient application is
/// approved. Returns the review body (status, assessment, note).
class _MilkAssessmentSheet extends StatefulWidget {
  const _MilkAssessmentSheet();

  @override
  State<_MilkAssessmentSheet> createState() => _MilkAssessmentSheetState();
}

class _MilkAssessmentSheetState extends State<_MilkAssessmentSheet> {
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
      volume: _n(_volume), unit: _unit, frequency: _frequency, feedingsPerDay: _n(_feedings), dailyVolumeMl: _n(_daily), days: _n(_days));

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
    Navigator.pop(context, <String, dynamic>{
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Form(
            key: _form,
            autovalidateMode: _attempted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
            onChanged: () => setState(() {}),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Milk Requirement Assessment', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const InfoBanner('Review the submitted documents on this page, then enter the requirement they support. '
                  'Approving saves this assessment and creates a Pending milk request.'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _volume,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Required milk volume *'),
                validator: (v) => _positive(v, 'the required volume', max: 100000),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'mL', label: Text('mL')), ButtonSegment(value: 'L', label: Text('Liters'))],
                selected: {_unit},
                onSelectionChanged: (s) => setState(() => _unit = s.first),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _frequency,
                decoration: const InputDecoration(labelText: 'Frequency *'),
                items: [for (final e in milkFrequencyLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _frequency = v ?? 'PerDay'),
              ),
              if (_frequency == 'PerFeeding')
                TextFormField(
                  controller: _feedings,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Feedings per day *'),
                  validator: (v) => _positive(v, 'the feedings per day', max: 24, integer: true),
                ),
              if (_frequency == 'Other') ...[
                TextFormField(
                  controller: _other,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Specify the frequency *'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Specify the frequency' : null,
                ),
                TextFormField(
                  controller: _daily,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Equivalent volume per day (mL) *'),
                  validator: (v) => _positive(v, 'the volume per day', max: 5000),
                ),
              ],
              TextFormField(
                controller: _days,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Number of days *'),
                validator: (v) => _positive(v, 'the number of days', max: 90, integer: true),
              ),
              TextFormField(
                controller: _notes,
                maxLength: 2000,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Assessment notes (optional)'),
              ),
              InfoBanner(
                t.totalMl == null
                    ? 'Total estimated requirement: enter the volume, frequency and number of days.'
                    : 'Total estimated requirement: ${formatMl(t.totalMl)} (${formatMl(t.dailyMl)} a day × ${_n(_days)} days)',
                icon: Icons.calculate_outlined,
              ),
              if ((t.dailyMl ?? 0) > 5000) const ErrorBanner('The daily requirement cannot be more than 5000 mL.'),
              const SizedBox(height: 12),
              FilledButton(style: wideButton, onPressed: _confirm, child: const Text('Confirm and approve')),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Correction of one manually encoded result (same rules as the website).
/// A reason is required; the server keeps the previous values.
class _ScreeningCorrectionSheet extends StatefulWidget {
  const _ScreeningCorrectionSheet({required this.api, required this.base, required this.result});
  final ApiClient api;
  final String base;
  final Map<String, dynamic> result;

  @override
  State<_ScreeningCorrectionSheet> createState() => _ScreeningCorrectionSheetState();
}

class _ScreeningCorrectionSheetState extends State<_ScreeningCorrectionSheet> {
  final _form = GlobalKey<FormState>();
  late String _result = '${widget.result['result'] ?? 'Pending'}';
  late DateTime _date = parseDate(widget.result['date']) ?? DateTime.now();
  late final _test = TextEditingController(text: '${widget.result['test'] ?? ''}');
  late final _laboratory = TextEditingController(text: '${widget.result['laboratory'] ?? ''}');
  late final _reference = TextEditingController(text: '${widget.result['labReference'] ?? ''}');
  late final _notes = TextEditingController(text: '${widget.result['notes'] ?? ''}');
  final _reason = TextEditingController();
  Map<String, dynamic>? _document;
  bool _uploading = false;

  @override
  void dispose() {
    for (final c in [_test, _laboratory, _reference, _notes, _reason]) {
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
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = mapOf(widget.result['document']);
    return Form(
      key: _form,
      child: _sheet(context, 'Correct laboratory result', [
        TextFormField(
          controller: _test,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Test name *'),
          validator: (v) => Validators.required(v, 'Test name'),
        ),
        SegmentedButton<String>(
          segments: [for (final r in labResults) ButtonSegment(value: r, label: Text(statusLabel(r)))],
          selected: {_result},
          onSelectionChanged: (s) => setState(() => _result = s.first),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: wideOutlined,
          icon: const Icon(Icons.calendar_today),
          label: Text('Result date: ${formatDate(_date)}'),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (d != null) setState(() => _date = d);
          },
        ),
        TextFormField(
          controller: _laboratory,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Laboratory *'),
          validator: (v) => Validators.required(v, 'Laboratory'),
        ),
        TextFormField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Laboratory reference (optional)')),
        OutlinedButton.icon(
          style: wideOutlined,
          onPressed: _uploading ? null : _upload,
          icon: const Icon(Icons.attach_file),
          label: Text(_document != null
              ? 'New document: ${_document!['originalFilename'] ?? 'attached'}'
              : current.isEmpty
                  ? 'Attach laboratory document'
                  : 'Replace document (${current['originalFilename'] ?? 'attached'})'),
        ),
        TextFormField(controller: _notes, maxLines: 2, maxLength: 1000, decoration: const InputDecoration(labelText: 'Notes')),
        TextFormField(
          controller: _reason,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Reason for the correction *'),
          validator: (v) => Validators.required(v, 'Reason'),
        ),
        FilledButton(
          style: wideButton,
          onPressed: _uploading
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(context, <String, dynamic>{
                    'test': _test.text.trim(),
                    'result': _result,
                    'date': formatDate(_date),
                    'laboratory': _laboratory.text.trim(),
                    'labReference': _reference.text.trim(),
                    'notes': _notes.text.trim(),
                    if (_document != null) 'documentId': _document!['_id'],
                    'reason': _reason.text.trim(),
                  });
                },
          child: const Text('Save correction'),
        ),
      ]),
    );
  }
}

/// Manual entry of one laboratory result (no OCR). The laboratory document is
/// attached for reference; a review step comes before saving.
class _ScreeningSheet extends StatefulWidget {
  const _ScreeningSheet({required this.api, required this.base});
  final ApiClient api;
  final String base;

  @override
  State<_ScreeningSheet> createState() => _ScreeningSheetState();
}

class _ScreeningSheetState extends State<_ScreeningSheet> {
  final _form = GlobalKey<FormState>();
  final _test = TextEditingController();
  final _notes = TextEditingController();
  final _laboratory = TextEditingController();
  final _reference = TextEditingController();
  String _result = 'Pending';
  DateTime _date = DateTime.now();
  Map<String, dynamic>? _document;
  bool _uploading = false;
  bool _reviewing = false;

  @override
  void dispose() {
    for (final c in [_test, _notes, _laboratory, _reference]) {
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
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Map<String, dynamic> _body() => <String, dynamic>{
        'test': _test.text.trim(),
        'result': _result,
        'date': formatDate(_date),
        'laboratory': _laboratory.text.trim(),
        if (_reference.text.trim().isNotEmpty) 'labReference': _reference.text.trim(),
        if (_document != null) 'documentId': _document!['_id'],
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      };

  @override
  Widget build(BuildContext context) {
    if (_reviewing) {
      return _sheet(context, 'Review laboratory result', [
        const InfoBanner('Check every value against the laboratory document before saving.', icon: Icons.fact_check_outlined),
        FactList([
          ('Test', _test.text.trim()),
          ('Result', statusLabel(_result)),
          ('Result date', formatDate(_date)),
          ('Laboratory', _laboratory.text.trim()),
          ('Reference', _reference.text.trim().isEmpty ? null : _reference.text.trim()),
          ('Document', _document == null ? 'Not attached' : '${_document!['originalFilename'] ?? 'Attached'}'),
          ('Notes', _notes.text.trim().isEmpty ? null : _notes.text.trim()),
        ]),
        OutlinedButton(style: wideOutlined, onPressed: () => setState(() => _reviewing = false), child: const Text('Back to edit')),
        const SizedBox(height: 8),
        FilledButton(style: wideButton, onPressed: () => Navigator.pop(context, _body()), child: const Text('Confirm and save')),
      ]);
    }
    return Form(
      key: _form,
      child: _sheet(context, 'Enter laboratory result', [
        const InfoBanner('Encode the result exactly as written on the laboratory document. Nothing is read from the file automatically.'),
        OutlinedButton.icon(
          style: wideOutlined,
          onPressed: _uploading ? null : _upload,
          icon: const Icon(Icons.attach_file),
          label: Text(_document == null ? 'Attach laboratory document' : 'Attached: ${_document!['originalFilename'] ?? 'document'}'),
        ),
        TextFormField(
          controller: _laboratory,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Laboratory *'),
          validator: (v) => Validators.required(v, 'Laboratory'),
        ),
        TextFormField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Laboratory reference (optional)')),
        TextFormField(
          controller: _test,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Test name (as stated on the laboratory result)'),
          validator: (v) => Validators.required(v, 'Test name'),
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Pending', label: Text('Pending')),
            ButtonSegment(value: 'Passed', label: Text('Passed')),
            ButtonSegment(value: 'Failed', label: Text('Failed')),
          ],
          selected: {_result},
          onSelectionChanged: (s) => setState(() => _result = s.first),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: wideOutlined,
          icon: const Icon(Icons.calendar_today),
          label: Text('Result date: ${formatDate(_date)}'),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (d != null) setState(() => _date = d);
          },
        ),
        TextFormField(controller: _notes, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
        FilledButton(
          style: wideButton,
          onPressed: _uploading
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  setState(() => _reviewing = true);
                },
          child: const Text('Review'),
        ),
      ]),
    );
  }
}

class _EligibilitySheet extends StatefulWidget {
  const _EligibilitySheet();

  @override
  State<_EligibilitySheet> createState() => _EligibilitySheetState();
}

class _EligibilitySheetState extends State<_EligibilitySheet> {
  String _status = 'Qualified';
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final required = screeningRemarksRequired.contains(_status);
    final error = screeningDecisionError(_status, _notes.text);
    return _sheet(context, 'Screening decision', [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in donorScreeningStatuses)
          ChoiceChip(label: Text(statusLabel(s)), selected: _status == s, onSelected: (_) => setState(() => _status = s)),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: _notes,
        maxLines: 3,
        maxLength: 2000,
        decoration: InputDecoration(labelText: required ? 'Remarks / reason (required)' : 'Remarks (optional)'),
        onChanged: (_) => setState(() {}),
      ),
      FilledButton(
        style: wideButton,
        onPressed: error != null
            ? null
            : () => Navigator.pop(context, <String, dynamic>{'eligibilityStatus': _status, if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim()}),
        child: const Text('Save'),
      ),
    ]);
  }
}
