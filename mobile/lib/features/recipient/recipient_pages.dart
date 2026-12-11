import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/local_fetch.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/portal_widgets.dart';
import '../../components/record_list.dart';

/// Mobile path of a recipient's own request (the website and staff use `/app/requests/:id`).
String myRequestPath(dynamic id) => '${Modules.myRequests.path}/$id';

String _age(dynamic dob) {
  final d = parseDate(dob);
  if (d == null) return 'â€”';
  final days = DateTime.now().difference(d).inDays;
  if (days < 60) return '$days days';
  final months = (days / 30.44).floor();
  return months < 24 ? '$months months' : '${(months / 12).floor()} years';
}

List<(String, String?)> childFacts(Map<String, dynamic> c) => [
      ('Name', c['name']?.toString()),
      ('Date of birth', day(c['dateOfBirth'])),
      ('Age today', _age(c['dateOfBirth'])),
      ('Sex', c['sex']?.toString()),
      ('Birth weight', c['birthWeightKg'] == null ? null : '${c['birthWeightKg']} kg'),
      ('Gestation at birth', c['gestationWeeks'] == null ? null : '${c['gestationWeeks']} weeks'),
    ];

// ============================================================ home

class RecipientHome extends StatelessWidget {
  const RecipientHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return MobileAsync<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        api.get('/recipients/me').then((r) => mapOf(r.data)).catchError((_) => <String, dynamic>{}),
        optionalList(api.get('/requests/mine')),
      ]),
      builder: (context, data, _) {
        final d = data[0] as Map<String, dynamic>;
        final rec = data[1] as Map<String, dynamic>;
        final requests = data[2] as List<Map<String, dynamic>>;
        final stats = mapOf(d['requestStats']);
        final news = mapOf(d['news']);
        final child = mapOf(rec['child']);
        final a = mapOf(rec['assessment']);
        final active = requests.where((r) => !closedRequestStatuses.contains(r['status'])).firstOrNull;
        final canRequest = active == null && rec['status'] == 'Active';
        // Recipient home leads with the open request, then figures and shortcuts.
        return [
          PortalHeader(
            greeting: 'Welcome, ${auth.user!.fullName}',
            caption: rec.isEmpty ? 'Recipient' : 'Recipient ${rec['recipientCode']}${child['name'] == null ? '' : ' · ${child['name']}'}',
            figure: '${stats['total'] ?? 0}',
            figureLabel: 'Milk requests made',
          ),
          if (rec.isEmpty) const Inset(InfoBanner('No recipient record is linked to this account yet. Contact the Human Milk Bank.')),
          if (active != null)
            StatusCard(
              title: 'Request ${active['requestNumber']}',
              status: requestLabel(active['status']),
              tone: statusTone('${active['status']}'),
              icon: Icons.local_drink_outlined,
              message: active['status'] == 'WaitingForMilkAvailability'
                  ? 'Approved and waiting for milk to become available. You will be notified.'
                  : active['status'] == 'ForCorrection'
                      ? 'Staff asked for a correction. Open the request to fix and resubmit it.'
                      : '${active['requestType']} Â· requested ${ml(active['requestedQuantityMl'])}'
                          '${active['approvedQuantityMl'] == null ? '' : ' Â· approved ${ml(active['approvedQuantityMl'])}'}',
              action: 'Track my request',
              onAction: () => milkLinkGo(context, Modules.myRequests.path),
            )
          else if (rec.isNotEmpty)
            StatusCard(
              title: 'Registration',
              status: '${rec['status']}',
              icon: Icons.how_to_reg_outlined,
              message: canRequest
                  ? 'You have no open milk request.'
                  : 'Your registration is ${statusLabel('${rec['status']}').toLowerCase()}. You can request milk once it is active.',
              action: canRequest ? 'Request donor milk' : null,
              onAction: canRequest ? () => milkLinkGo(context, Modules.requestMilk.path) : null,
            ),
          FigureGrid(tiles: [
            FigureTile(label: 'Pending', value: '${stats['pending'] ?? 0}', icon: Icons.pending_actions,
                onTap: () => milkLinkGo(context, Modules.myRequests.path)),
            FigureTile(label: 'Approved', value: '${stats['approved'] ?? 0}', icon: Icons.check_circle_outline,
                onTap: () => milkLinkGo(context, Modules.myRequests.path)),
            FigureTile(label: 'Fulfilled', value: '${stats['fulfilled'] ?? 0}', icon: Icons.task_alt,
                onTap: () => milkLinkGo(context, Modules.myRequestHistory.path)),
            FigureTile(label: 'Assessed quantity', value: a.isEmpty ? '-' : ml(a['assessedQuantityMl']), icon: Icons.assignment_turned_in_outlined,
                onTap: () => milkLinkGo(context, Modules.assessment.path)),
          ]),
          QuickActionGrid(actions: [
            QuickAction('Request Donor Milk', Icons.add_circle_outline, Modules.requestMilk.path, primary: true),
            QuickAction('Track My Request', Icons.track_changes_outlined, Modules.myRequests.path),
            QuickAction('Request History', Icons.history, Modules.myRequestHistory.path),
            QuickAction('Events', Icons.event_outlined, Modules.events.path),
            QuickAction('Announcements', Icons.campaign_outlined, Modules.announcements.path),
            QuickAction('Articles', Icons.menu_book_outlined, Modules.articles.path),
          ]),
          if (child.isNotEmpty)
            SectionCard(
              title: 'Child',
              trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.childInfo.path), child: const Text('Details')),
              child: FactList([
                ('Name', child['name']?.toString()),
                ('Age today', _age(child['dateOfBirth'])),
              ]),
            ),
          SectionCard(
            title: 'Recent requests',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.myRequestHistory.path), child: const Text('History')),
            child: requests.isEmpty
                ? const Text('No requests yet.')
                : Column(children: [
                    for (final r in requests.take(3))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${r['requestNumber']} Â· ${ml(r['requestedQuantityMl'])}'),
                        subtitle: Text('${r['requestType']} Â· ${day(r['requestDate'])}'),
                        trailing: StatusBadge(requestLabel(r['status'])),
                        onTap: () => milkLinkGo(context, myRequestPath(r['_id'])),
                      ),
                  ]),
          ),
          NewsSection(title: 'Latest announcements', items: asMaps(news['announcements']), type: 'announcements'),
          NewsSection(title: 'Articles for families', items: asMaps(news['articles']), type: 'articles'),
        ];
      },
    );
  }
}

// ============================================================ requests

/// Without [history]: Track My Request, the open request as a vertical
/// tracker with staff remarks. With [history]: every request as cards.
class MyRequestsMobile extends StatefulWidget {
  const MyRequestsMobile({super.key, required this.auth, this.history = false});
  final AuthController auth;
  final bool history;

  @override
  State<MyRequestsMobile> createState() => _MyRequestsMobileState();
}

class _MyRequestsMobileState extends State<MyRequestsMobile> {
  // `_group` lets the filter sheet filter by Pending / Approved / Fulfilled.
  late final MobileListQuery _q = MobileListQuery(
    fetch: localFetch(
      () async => asMaps((await widget.auth.api.get('/requests/mine')).data).map((r) => {...r, '_group': requestGroupOf(r['status'])}).toList(),
      searchKeys: const ['requestNumber', 'facility', 'requestType'],
    ),
    sortKey: 'requestDate',
  );

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.history ? _history(context) : _track(context);

  Widget _track(BuildContext context) {
    return MobileAsync<List<Map<String, dynamic>>>(
      load: () async => asMaps((await widget.auth.api.get('/requests/mine')).data),
      builder: (context, all, _) {
        final open = all.where((r) => !closedRequestStatuses.contains(r['status'])).toList();
        if (open.isEmpty) {
          return [
            const StatusCard(
              title: 'No open request',
              message: 'You have no milk request in progress. You can have one open request at a time.',
              icon: Icons.track_changes_outlined,
            ),
            Inset(FilledButton.icon(
              style: wideButton,
              onPressed: () => milkLinkGo(context, Modules.requestMilk.path),
              icon: const Icon(Icons.add),
              label: const Text('Request donor milk'),
            )),
            Inset(OutlinedButton(style: wideOutlined, onPressed: () => milkLinkGo(context, Modules.myRequestHistory.path), child: const Text('Request history'))),
          ];
        }
        return [for (final r in open) ...trackerCards(context, r)];
      },
    );
  }

  Widget _history(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Request ID, type or facility',
      emptyMessage: 'No requests yet.',
      filters: [
        MobileFilter('_group', 'Status group', requestGroups.keys.toList(), labels: requestGroupLabels),
        MobileFilter('status', 'Exact status', requestStatusLabels.keys.toList(), labels: requestStatusLabels),
        const MobileFilter('requestType', 'Request type', ['Inpatient', 'Outpatient']),
      ],
      sorts: const [
        MobileSort('requestDate', 'Newest first'),
        MobileSort('requestDate', 'Oldest first', ascending: true),
        MobileSort('requestedQuantityMl', 'Largest quantity'),
      ],
      itemBuilder: (context, r) {
        final fulfilled = requestFulfilledAt(r);
        return RecordCard(
          title: '${r['requestNumber']}',
          status: requestLabel(r['status']),
          lines: [
            (Icons.event, 'Submitted ${day(r['requestDate'])} · ${r['requestType']}'),
            (Icons.local_drink_outlined, 'Requested ${ml(r['requestedQuantityMl'])} · approved ${ml(r['approvedQuantityMl'])}'),
            if (fulfilled != null) (Icons.task_alt, 'Fulfilled ${formatDate(fulfilled)}'),
          ],
          onTap: () => milkLinkGo(context, myRequestPath(r['_id'])),
        );
      },
    );
  }
}

/// The tracker for one request: key facts, timeline and staff remarks.
List<Widget> trackerCards(BuildContext context, Map<String, dynamic> r) {
  final remarks = requestRemarks(r);
  return [
    StatusCard(
      title: 'Request ${r['requestNumber']}',
      status: requestLabel(r['status']),
      tone: statusTone('${r['status']}'),
      icon: Icons.local_drink_outlined,
      message: r['status'] == 'WaitingForMilkAvailability'
          ? 'Approved and waiting for milk to become available. You will be notified.'
          : r['status'] == 'ForCorrection'
              ? 'Staff asked for a correction. Open the details to fix and resubmit.'
              : 'Last update ${formatDateTime(requestLastUpdate(r))}.',
      action: 'Full details',
      onAction: () => milkLinkGo(context, myRequestPath(r['_id'])),
    ),
    SectionCard(
      title: 'Summary',
      child: FactList([
        ('Request ID', '${r['requestNumber']}'),
        ('Submitted', day(r['requestDate'])),
        ('Requested quantity', ml(r['requestedQuantityMl'])),
        ('Approved quantity', ml(r['approvedQuantityMl'])),
        ('Current status', requestLabel(r['status'])),
        ('Last update', formatDateTime(requestLastUpdate(r))),
      ]),
    ),
    SectionCard(title: 'Status timeline', child: ProgressTimeline(requestTimeline(r))),
    SectionCard(
      title: 'Staff remarks and instructions',
      child: remarks.isEmpty
          ? const Text('No remarks from the Human Milk Bank yet.')
          : Column(children: [
              for (final m in remarks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text(m.text),
                  subtitle: Text('${requestLabel(m.status)} · ${formatDateTime(m.at)}'),
                ),
            ]),
    ),
  ];
}

/// A recipient's own request: status, progress, documents, and the owner's
/// actions (correct and resubmit, cancel, attach documents).
class MyRequestDetailMobile extends StatefulWidget {
  const MyRequestDetailMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<MyRequestDetailMobile> createState() => _MyRequestDetailMobileState();
}

class _MyRequestDetailMobileState extends State<MyRequestDetailMobile> {
  bool _busy = false;

  ApiClient get _api => widget.auth.api;
  String get _base => '/requests/${widget.id}';

  Future<void> _run(Future<void> Function() call, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    await runAction(context, call, done, reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(Future<void> Function() reload) async {
    final reason = await showReasonSheet(context,
        title: 'Cancel request', message: 'This is recorded in the request history.', confirm: 'Cancel request', destructive: true);
    if (reason == null) return;
    await _run(() => _api.post('$_base/cancel', body: {'reason': reason}), 'Request cancelled.', reload);
  }

  Future<void> _resubmit(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CorrectionSheet(request: r),
    );
    if (body != null) await _run(() => _api.patch(_base, body: body), 'Request corrected and resubmitted.', reload);
  }

  Future<void> _attach(String kind, Future<void> Function() reload) async {
    final f = await pickDocument(context);
    if (f == null) return;
    await _run(() => _api.multipart('$_base/documents', fields: {'kind': kind}, files: [f]), 'Document attached.', reload);
  }

  @override
  Widget build(BuildContext context) {
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get(_base)).data),
      builder: (context, r, reload) {
        final st = '${r['status']}';
        final patient = mapOf(r['patientSnapshot']);
        final assess = mapOf(r['assessmentSnapshot']);
        final disp = mapOf(r['dispensing']);
        final delivery = mapOf(disp['deliveryDetails']);
        final docs = mapOf(r['documents']);
        final open = !closedRequestStatuses.contains(st);
        return [
          if (_busy) const LinearProgressIndicator(),
          Inset(Row(children: [
            Expanded(child: Text('${r['requestNumber']}', style: Theme.of(context).textTheme.titleLarge)),
            StatusBadge(requestLabel(st)),
          ])),
          Inset(Text('${r['requestType']} request Â· ${day(r['requestDate'])} Â· ${r['childName'] ?? ''}', style: Theme.of(context).textTheme.bodySmall)),
          if (st == 'ForCorrection')
            Inset(InfoBanner('Staff asked for a correction: ${mapOf(r['approval'])['decisionReason'] ?? 'see the progress below'}.',
                icon: Icons.info_outline, color: MilkLinkColors.warning)),
          if (st == 'WaitingForMilkAvailability')
            const Inset(InfoBanner('This request is waiting for milk to become available because you chose to wait.', icon: Icons.hourglass_bottom)),
          if (st == 'ForCorrection')
            Inset(FilledButton.icon(
              style: wideButton,
              onPressed: _busy ? null : () => _resubmit(r, reload),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Correct and resubmit'),
            )),
          SectionCard(
            title: 'Request',
            child: FactList([
              ('Requested', ml(r['requestedQuantityMl'])),
              ('Approved', ml(r['approvedQuantityMl'])),
              ('Dispensed', ml(disp['dispensedQuantityMl'])),
              ('Willing to wait', r['willingToWait'] == true ? 'Yes' : 'No'),
              if (r['facility'] != null) ('Facility and ward', '${r['facility']} Â· ${r['ward'] ?? ''}'),
              if (patient['weightKg'] != null) ('Weight at request', '${patient['weightKg']} kg'),
              ('Reviewer note', mapOf(r['approval'])['decisionReason']?.toString()),
            ]),
          ),
          Inset(Text('Last update ${formatDateTime(requestLastUpdate(r))}', style: Theme.of(context).textTheme.bodySmall)),
          SectionCard(title: 'Progress', child: ProgressTimeline(requestTimeline(r))),
          if (requestRemarks(r).isNotEmpty)
            SectionCard(
              title: 'Staff remarks and instructions',
              child: Column(children: [
                for (final m in requestRemarks(r))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.chat_bubble_outline),
                    title: Text(m.text),
                    subtitle: Text('${requestLabel(m.status)} · ${formatDateTime(m.at)}'),
                  ),
              ]),
            ),
          if (disp['method'] != null)
            SectionCard(
              title: 'Release and hand-over',
              child: FactList([
                ('Method', '${disp['method']}'),
                ('Released', when(disp['releaseDate'])),
                ('Received by', disp['receivingPerson']?.toString()),
                if (disp['method'] == 'Delivery') ('Delivery address', delivery['address']?.toString()),
                if (delivery['deliveredAt'] != null) ('Delivered', when(delivery['deliveredAt'])),
                ('Completed', when(disp['completedAt'])),
              ]),
            ),
          SectionCard(
            title: 'Supporting documents',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final e in requestDocumentKinds.entries) ...[
                Row(children: [
                  Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
                  if (open)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _attach(e.key, reload),
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Attach'),
                    ),
                ]),
                DocumentTiles(api: _api, files: asMaps(docs[e.key]), emptyText: 'None attached.'),
                const SizedBox(height: 8),
              ],
            ]),
          ),
          SectionCard(
            title: 'Assessment at request',
            child: assess.isEmpty
                ? const Text('No assessment was on record when this request was made.')
                : FactList([
                    ('Assessed quantity', ml(assess['assessedQuantityMl'])),
                    ('Period', '${day(assess['periodStart'])} to ${day(assess['periodEnd'])}'),
                  ]),
          ),
          if (recipientCancellable.contains(st))
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _busy ? null : () => _cancel(reload),
              icon: const Icon(Icons.cancel_outlined, color: MilkLinkColors.error),
              label: const Text('Cancel request', style: TextStyle(color: MilkLinkColors.error)),
            )),
        ];
      },
    );
  }
}

class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  late String _type = '${widget.request['requestType']}';
  late final _qty = TextEditingController(text: '${widget.request['requestedQuantityMl'] ?? ''}');
  late final _facility = TextEditingController(text: '${widget.request['facility'] ?? ''}');
  late final _ward = TextEditingController(text: '${widget.request['ward'] ?? ''}');
  late final _weight = TextEditingController(text: '${mapOf(widget.request['patientSnapshot'])['weightKg'] ?? ''}');
  late bool _wait = widget.request['willingToWait'] == true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_qty, _facility, _ward, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final err = requestFormError(type: _type, quantity: _qty.text, facility: _facility.text, ward: _ward.text);
    final w = _weight.text.trim();
    final weight = num.tryParse(w);
    if (err != null || (w.isNotEmpty && (weight == null || weight < 0.2 || weight > 30))) {
      setState(() => _error = err ?? 'Enter a weight between 0.2 and 30 kg');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'requestType': _type,
      'requestedQuantityMl': num.parse(_qty.text.trim()),
      'willingToWait': _wait,
      if (_type == 'Inpatient') 'facility': _facility.text.trim(),
      if (_type == 'Inpatient') 'ward': _ward.text.trim(),
      if (weight != null) 'weightKg': weight,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Correct and resubmit', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (_error != null) ErrorBanner(_error!),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'Outpatient', label: Text('Outpatient')), ButtonSegment(value: 'Inpatient', label: Text('Inpatient'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Requested quantity (mL)')),
            const SizedBox(height: 12),
            TextField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: "Baby's current weight in kg (optional)"),
            ),
            if (_type == 'Inpatient') ...[
              const SizedBox(height: 12),
              TextField(controller: _facility, maxLength: 150, decoration: const InputDecoration(labelText: 'Hospital / facility')),
              TextField(controller: _ward, maxLength: 100, decoration: const InputDecoration(labelText: 'Ward')),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Willing to wait if milk is not available right away'),
              value: _wait,
              onChanged: (v) => setState(() => _wait = v),
            ),
            FilledButton(style: wideButton, onPressed: _save, child: const Text('Resubmit')),
          ]),
        ),
      ),
    );
  }
}

// ============================================================ child and assessment

class ChildInfoMobile extends StatelessWidget {
  const ChildInfoMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/recipients/me')).data),
      builder: (context, rec, _) => [
        const Inset(Text('As recorded from your signed application. Contact the Human Milk Bank to correct it.')),
        SectionCard(title: '${mapOf(rec['child'])['name'] ?? 'Child'}', child: FactList(childFacts(mapOf(rec['child'])))),
      ],
    );
  }
}

class AssessmentMobile extends StatelessWidget {
  const AssessmentMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/recipients/me')).data),
      builder: (context, rec, _) {
        final a = mapOf(rec['assessment']);
        final history = asMaps(rec['assessmentHistory']);
        return [
          const Inset(Text('The assessed quantity limits how much milk can be approved for each request. '
              'Assessments are made by Human Milk Bank staff and cannot be changed here.')),
          SectionCard(
            title: 'Current assessment',
            child: a.isEmpty
                ? const Text('No assessment is on record yet.')
                : FactList([
                    ('Assessed quantity', ml(a['assessedQuantityMl'])),
                    ('Period', '${day(a['periodStart'])} to ${day(a['periodEnd'])}'),
                    ('Assessed on', day(a['assessedAt'])),
                    ('Notes', a['notes']?.toString()),
                  ]),
          ),
          if (history.isNotEmpty)
            SectionCard(
              title: 'Previous assessments',
              child: Column(children: [
                for (final h in history.reversed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(ml(h['assessedQuantityMl'])),
                    subtitle: Text('${day(h['periodStart'])} to ${day(h['periodEnd'])}${h['notes'] != null ? ' Â· ${h['notes']}' : ''}'),
                  ),
              ]),
            ),
        ];
      },
    );
  }
}
