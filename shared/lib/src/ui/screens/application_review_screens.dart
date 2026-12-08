import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/milklink_app.dart';
import '../../auth/auth_controller.dart';
import '../../forms/contract.dart';
import '../../theme/milklink_colors.dart';
import '../widgets.dart';

const _statuses = ['Submitted', 'UnderReview', 'ForCorrection', 'Approved', 'Rejected'];

/// Mirrors backend services/applicationCommon.js TRANSITIONS.
const _transitions = <String, List<String>>{
  'Submitted': ['UnderReview', 'ForCorrection', 'Approved', 'Rejected'],
  'UnderReview': ['ForCorrection', 'Approved', 'Rejected'],
  'ForCorrection': ['UnderReview', 'Rejected'],
  'Approved': [],
  'Rejected': [],
};

String _label(String status) => status.replaceAllMapped(RegExp(r'(?<=[a-z])([A-Z])'), (m) => ' ${m[1]}');

DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
String _day(dynamic v) {
  final d = _date(v);
  return d == null ? '-' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Future<void> _openLink(BuildContext context, Future<dynamic> Function() fetch) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final data = await fetch();
    await launchUrl(Uri.parse((data as Map)['url'].toString()), mode: LaunchMode.externalApplication);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
  }
}

/// Staff list of donor or recipient applications.
class ApplicationListScreen extends StatefulWidget {
  const ApplicationListScreen({super.key, required this.auth, required this.kind});
  final AuthController auth;
  final String kind;

  @override
  State<ApplicationListScreen> createState() => _ApplicationListScreenState();
}

class _ApplicationListScreenState extends State<ApplicationListScreen> {
  final _search = TextEditingController();
  String? _status = 'Submitted';
  final List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _pages = 1;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant ApplicationListScreen old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind) _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _items.clear();
    _page = 1;
    await _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/${widget.kind}-applications', query: {
        'page': '$_page',
        'limit': '20',
        'status': _status,
        'q': _search.text.trim(),
      });
      setState(() {
        _items.addAll(List<Map<String, dynamic>>.from(r.data as List));
        _pages = (r.meta?['pages'] as num?)?.toInt() ?? 1;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _name(Map<String, dynamic> a) {
    if (widget.kind == 'donor') {
      final p = (a['personal'] as Map?) ?? const {};
      return '${p['firstName'] ?? ''} ${p['lastName'] ?? ''}';
    }
    final g = (a['guardian'] as Map?) ?? const {};
    final c = (a['child'] as Map?) ?? const {};
    return '${g['firstName'] ?? ''} ${g['lastName'] ?? ''} · Child: ${c['name'] ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.kind == 'donor' ? 'Donor applications' : 'Recipient applications';
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        SizedBox(
          width: 360,
          child: TextField(
            controller: _search,
            decoration: const InputDecoration(labelText: 'Search reference or name', prefixIcon: Icon(Icons.search)),
            onSubmitted: (_) => _reload(),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in [null, ..._statuses])
            ChoiceChip(
              label: Text(s == null ? 'All' : _label(s)),
              selected: _status == s,
              onSelected: (_) {
                _status = s;
                _reload();
              },
            ),
        ]),
        const SizedBox(height: 12),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _error == null && _items.isEmpty) const EmptyState('No applications found.'),
        ..._items.map((a) => Card(
              child: ListTile(
                title: Text(_name(a)),
                subtitle: Text('${a['referenceNumber']} · Submitted ${_day(a['submittedAt'])}'
                    '${widget.kind == 'recipient' && a['whenNeeded'] != null ? ' · Needed: ${a['whenNeeded']}' : ''}'),
                trailing: StatusBadge(_label(a['status'].toString())),
                onTap: () => milkLinkGo(context, '/app/applications/${widget.kind}/${a['_id']}'),
              ),
            )),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (!_loading && _page < _pages)
          TextButton(
            onPressed: () {
              _page += 1;
              _fetch();
            },
            child: const Text('Load more'),
          ),
      ]),
    );
  }
}

/// Full application with documents, signed PDF and (for staff) review actions.
class ApplicationDetailScreen extends StatefulWidget {
  const ApplicationDetailScreen({super.key, required this.auth, required this.kind, required this.id});
  final AuthController auth;
  final String kind;
  final String id;

  @override
  State<ApplicationDetailScreen> createState() => _ApplicationDetailScreenState();
}

class _ApplicationDetailScreenState extends State<ApplicationDetailScreen> {
  Map<String, dynamic>? _app;
  ApplicationContract? _contract;
  String? _error;
  bool _busy = false;

  bool get _isDonor => widget.kind == 'donor';
  bool get _canReview => widget.auth.user!.can([_isDonor ? 'donors.manage' : 'recipients.manage']);
  bool get _canScreen => _isDonor && widget.auth.user!.can(['donors.manage', 'laboratory.manage']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        widget.auth.api.get('/${widget.kind}-applications/${widget.id}'),
        ApplicationContract.load(widget.kind),
      ]);
      setState(() {
        _app = Map<String, dynamic>.from((results[0] as dynamic).data as Map);
        _contract = results[1] as ApplicationContract;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      await _load();
      if (success != null) messenger.showSnackBar(SnackBar(content: Text(success)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- Dialogs ----------

  Future<void> _review(String status) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Set status: ${_label(status)}'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: note,
            maxLines: 4,
            maxLength: 2000,
            decoration: InputDecoration(labelText: status == 'Approved' ? 'Note (optional)' : 'Reason / note for the record'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (ok != true) return;
    if (status != 'Approved' && status != 'UnderReview' && text.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please give a reason.')));
      return;
    }
    await _run(
      () => widget.auth.api.patch('/${widget.kind}-applications/${widget.id}/review', body: {'status': status, if (text.isNotEmpty) 'note': text}),
      success: 'Status updated.',
    );
  }

  Future<void> _addScreening() async {
    final test = TextEditingController();
    final notes = TextEditingController();
    String result = 'Pending';
    DateTime date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          scrollable: true,
          title: const Text('Record screening result'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: test, decoration: const InputDecoration(labelText: 'Test name (as stated on the laboratory result)')),
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                for (final r in ['Pending', 'Passed', 'Failed'])
                  ChoiceChip(label: Text(r), selected: result == r, onSelected: (_) => setD(() => result = r)),
              ]),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today),
                label: Text('Result date: ${_day(date.toIso8601String())}'),
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now());
                  if (d != null) setD(() => date = d);
                },
              ),
              const SizedBox(height: 12),
              TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    final body = {
      'test': test.text.trim(),
      'result': result,
      'date': '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      if (notes.text.trim().isNotEmpty) 'notes': notes.text.trim(),
    };
    test.dispose();
    notes.dispose();
    if (ok != true) return;
    await _run(() => widget.auth.api.post('/donor-applications/${widget.id}/screening', body: body), success: 'Screening result recorded.');
  }

  Future<void> _setEligibility(String donorId) async {
    String status = 'Eligible';
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          scrollable: true,
          title: const Text('Donor eligibility decision'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 8, children: [
                for (final s in ['Pending', 'Eligible', 'Deferred', 'Ineligible'])
                  ChoiceChip(label: Text(s), selected: status == s, onSelected: (_) => setD(() => status = s)),
              ]),
              const SizedBox(height: 12),
              TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Basis for the decision')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    final text = notes.text.trim();
    notes.dispose();
    if (ok != true) return;
    await _run(
      () => widget.auth.api.patch('/donors/$donorId/eligibility', body: {'eligibilityStatus': status, if (text.isNotEmpty) 'notes': text}),
      success: 'Eligibility saved.',
    );
  }

  // ---------- Rendering helpers ----------

  Widget _card(String title, List<Widget> children, {Widget? action}) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)), if (action != null) action]),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _kv(String k, dynamic v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Wrap(children: [
          SizedBox(width: 220, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(v == null || v.toString().isEmpty ? '-' : v.toString()),
        ]),
      );

  String _yn(dynamic v) => v == true ? 'Yes' : (v == false ? 'No' : '-');

  Map<String, Map<String, dynamic>> _answers(Map<String, dynamic> a) {
    if (_isDonor) {
      final ans = (a['answers'] as Map?) ?? const {};
      return ans.map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from((v as Map?) ?? const {})));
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
    List<Map<String, dynamic>> list(dynamic v) => ((v as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    if (_isDonor) return list(a['labDocuments']);
    final s = (a['supportingDocuments'] as Map?) ?? const {};
    return [...list(s['prescription']), ...list(s['clinicalAbstract']), ...list(s['others'])];
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ResponsiveCenter(child: Column(children: [ErrorBanner(_error!), OutlinedButton(onPressed: _load, child: const Text('Retry'))]));
    final a = _app;
    final c = _contract;
    if (a == null || c == null) return const Center(child: CircularProgressIndicator());

    final status = a['status'].toString();
    final pdf = (a['pdf'] as Map?) ?? const {};
    final pdfStatus = pdf['status']?.toString() ?? 'Pending';
    final answers = _answers(a);
    final consent = (a['consent'] as Map?) ?? const {};
    final donor = _isDonor ? (a['donor'] as Map?) : null;
    final base = '/${widget.kind}-applications/${widget.id}';

    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 960,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
            Text(a['referenceNumber'].toString(), style: Theme.of(context).textTheme.headlineMedium),
            StatusBadge(_label(status)),
          ]),
          Text('Submitted ${formatDateTime(_date(a['submittedAt']))} · Language: ${a['language'] == 'tl' ? 'Tagalog' : 'English'}'),
          const SizedBox(height: 12),

          _card('Signed application PDF', [
            if (pdfStatus == 'Generated')
              Align(
                alignment: Alignment.centerLeft,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Open signed PDF'),
                  onPressed: () => _openLink(context, () async => (await widget.auth.api.get('$base/pdf', query: {'download': 'true'})).data),
                ),
              )
            else ...[
              InfoBanner('PDF status: $pdfStatus', color: MilkLinkColors.warning),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _run(() => widget.auth.api.post('$base/pdf/retry'), success: 'PDF generation retried.'),
                  child: const Text('Retry PDF generation'),
                ),
              ),
            ],
          ]),

          if (_canReview && (_transitions[status] ?? const []).isNotEmpty)
            _card('Review decision', [
              const Text('Decisions are recorded in the audit log. Approval does not decide donor eligibility or milk availability.'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in _transitions[status]!)
                  if (s == 'Approved')
                    ElevatedButton(onPressed: _busy ? null : () => _review(s), child: Text(_label(s)))
                  else
                    OutlinedButton(onPressed: _busy ? null : () => _review(s), child: Text(_label(s))),
              ]),
            ]),

          if (_isDonor && donor != null)
            _card('Donor record', [
              _kv('Donor code', donor['donorCode']),
              _kv('Verification', donor['verificationStatus']),
              _kv('Eligibility', donor['eligibilityStatus']),
            ],
                action: _canReview && donor['verificationStatus'] == 'Verified'
                    ? TextButton(onPressed: _busy ? null : () => _setEligibility(donor['_id'].toString()), child: const Text('Set eligibility'))
                    : null),

          if (_isDonor) ..._donorApplicant(a) else ..._recipientApplicant(a),

          for (final s in c.sections)
            _card('${s.title.en} / ${s.title.tl}', [
              for (final q in s.questions.where((q) => q.isShown(answers[s.id] ?? const {})))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.label.en, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(q.label.tl, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                    Text(ApplicationContract.formatAnswer(q, answers[s.id]?[q.id], answers[s.id] ?? const {}, Lang.en)),
                  ]),
                ),
            ]),

          _card('Documents', [
            if (_documents(a).isEmpty) const Text('No documents were submitted.'),
            for (final d in _documents(a))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(d['mimeType'] == 'application/pdf' ? Icons.picture_as_pdf : Icons.image),
                title: Text(d['originalFilename']?.toString() ?? 'Document'),
                subtitle: Text(d['category']?.toString() ?? ''),
                trailing: TextButton(
                  onPressed: () => _openLink(context, () async => (await widget.auth.api.get('/files/${d['_id']}/access')).data),
                  child: const Text('View'),
                ),
              ),
          ]),

          if (_isDonor)
            _card('Screening results', [
              const Text('Record results exactly as reported by the laboratory. MilkLink does not interpret them.'),
              const SizedBox(height: 8),
              if (((a['screeningResults'] as List?) ?? const []).isEmpty) const Text('No results recorded.'),
              for (final r in (a['screeningResults'] as List?) ?? const [])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['test']} - ${r['result']}'),
                  subtitle: Text('${_day(r['date'])} · ${(r['recordedBy'] as Map?)?['fullName'] ?? ''}${r['notes'] != null ? '\n${r['notes']}' : ''}'),
                ),
            ], action: _canScreen ? TextButton(onPressed: _busy ? null : _addScreening, child: const Text('Add result')) : null),

          _card('Consent & signature', [
            for (final s in c.consent) _kv(s.text.en, consent[s.id] == true ? 'Accepted' : 'Not accepted'),
            _kv('Printed name', consent['printedName']),
            _kv('Consent version', consent['version']),
            _kv('Signed at', formatDateTime(_date(consent['acceptedAt']))),
            const Text('The signature image is in the signed PDF.'),
          ]),

          _card('History', [
            for (final h in (a['statusHistory'] as List?) ?? const [])
              _kv(formatDateTime(_date(h['at'])), '${h['from'] != null ? '${_label(h['from'].toString())} → ' : ''}${_label(h['to'].toString())}${h['note'] != null ? ' · ${h['note']}' : ''}'),
            for (final n in (a['reviewNotes'] as List?) ?? const [])
              _kv('Note ${formatDateTime(_date(n['at']))}', '${n['note']} (${(n['by'] as Map?)?['fullName'] ?? ''})'),
          ]),
          const SizedBox(height: 32),
        ]),
      ),
    );
  }

  List<Widget> _donorApplicant(Map<String, dynamic> a) {
    final p = (a['personal'] as Map?) ?? const {};
    final addr = (p['address'] as Map?) ?? const {};
    return [
      _card('Personal information', [
        _kv('Name', [p['firstName'], p['middleName'], p['lastName']].where((x) => x != null && x.toString().isNotEmpty).join(' ')),
        _kv('Date of birth', _day(p['dateOfBirth'])),
        _kv('Contact number', p['contactNumber']),
        _kv('Email', p['email'] ?? 'Not provided'),
        _kv('Address', [addr['street'], addr['barangay'], addr['city']].where((x) => x != null).join(', ')),
        _kv('Outside Pasig City', _yn(addr['outsidePasig'])),
        _kv('Donor type', p['donorType']),
      ]),
      _card('Children', [
        for (final ch in (a['children'] as List?) ?? const [])
          _kv(ch['name'].toString(), '${_day(ch['dateOfBirth'])} · ${ch['sex']} · ${ch['birthWeightKg']} kg · ${ch['gestationWeeks']} wks'),
      ]),
    ];
  }

  List<Widget> _recipientApplicant(Map<String, dynamic> a) {
    final g = (a['guardian'] as Map?) ?? const {};
    final ch = (a['child'] as Map?) ?? const {};
    return [
      _card('Parent / Guardian', [
        _kv('Name', [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null).join(' ')),
        _kv('Relationship', g['relationship']),
        _kv('Contact number', g['contactNumber']),
        _kv('Email', g['email'] ?? 'Not provided'),
        _kv('Resides in Pasig City', _yn(g['residesInPasig'])),
        _kv('Address', [g['street'], g['barangay'], g['city'], g['province']].where((x) => x != null && x.toString().isNotEmpty).join(', ')),
      ]),
      _card('Child', [
        _kv('Name', ch['name']),
        _kv('Date of birth', _day(ch['dateOfBirth'])),
        _kv('Sex', ch['sex']),
        _kv('Birth weight', '${ch['birthWeightKg']} kg'),
        _kv('Gestation at birth', '${ch['gestationWeeks']} weeks'),
      ]),
    ];
  }
}

/// Signed-in donor or recipient: their own submitted applications.
class MyApplicationScreen extends StatefulWidget {
  const MyApplicationScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MyApplicationScreen> createState() => _MyApplicationScreenState();
}

class _MyApplicationScreenState extends State<MyApplicationScreen> {
  List<Map<String, dynamic>>? _apps;
  String? _error;

  String get _kind => widget.auth.user!.role == 'Donor' ? 'donor' : 'recipient';

  @override
  void initState() {
    super.initState();
    widget.auth.api.get('/$_kind-applications/mine').then((r) {
      setState(() => _apps = List<Map<String, dynamic>>.from(r.data as List));
    }).catchError((e) {
      setState(() => _error = errorText(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ResponsiveCenter(child: ErrorBanner(_error!));
    if (_apps == null) return const Center(child: CircularProgressIndicator());
    if (_apps!.isEmpty) return const EmptyState('No application is linked to your account.');
    // The newest application is shown in full; owners have read-only access.
    return ApplicationDetailScreen(auth: widget.auth, kind: _kind, id: _apps!.first['_id'].toString());
  }
}
