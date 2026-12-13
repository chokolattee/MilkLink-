import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_records.dart';
import '../../components/step_form.dart';
import '../../components/upload_tile.dart';
import 'recipient_pages.dart';

/// Request Donor Milk as a step form: type, details, documents, review.
/// The request is created once (Idempotency-Key, so a retry never makes a
/// second one); then each document is uploaded. Failed uploads can be retried
/// here or attached later from the request.
class RequestMilkMobile extends StatefulWidget {
  const RequestMilkMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<RequestMilkMobile> createState() => _RequestMilkMobileState();
}

class _Upload {
  _Upload(this.kind, this.file);
  final String kind;
  final UploadFile file;
  String state = 'Waiting'; // Waiting, Uploading, Uploaded, Failed
  String? error;
}

class _RequestMilkMobileState extends State<RequestMilkMobile> {
  final _key = uuidV4();
  late final Future<Map<String, dynamic>> _gate = _loadGate();

  String _type = 'Outpatient';
  final _qty = TextEditingController(); // daily volume (mL)
  final _days = TextEditingController();
  final _facility = TextEditingController();
  final _ward = TextEditingController();
  final _weight = TextEditingController();
  final _diagnosis = TextEditingController();
  final _notes = TextEditingController();
  final Map<String, UploadFile?> _files = {for (final k in requestDocumentKinds.keys) k: null};

  bool _submitting = false;
  String? _error;
  String? _createdId;
  List<_Upload> _uploads = [];

  ApiClient get _api => widget.auth.api;

  String _totalText() {
    final t = requestTotalMl(_qty.text.trim(), _days.text.trim());
    return t > 0 ? ml(t) : '—';
  }

  @override
  void dispose() {
    for (final c in [_qty, _days, _facility, _ward, _weight, _diagnosis, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Eligibility from the server: recipient and child, current assessment,
  /// any open request and released-milk availability. Submit repeats the checks.
  Future<Map<String, dynamic>> _loadGate() async {
    final el = mapOf((await _api.get('/requests/eligibility')).data);
    // Defaults from the approved registration (hospital admission); the family can change them.
    final p = mapOf(el['prefill']);
    if (p['requestType'] == 'Inpatient') _type = 'Inpatient';
    if (_facility.text.isEmpty && p['facility'] != null) _facility.text = '${p['facility']}';
    return el;
  }

  Future<void> _uploadAll() async {
    for (final u in _uploads.where((u) => u.state != 'Uploaded')) {
      setState(() => u.state = 'Uploading');
      try {
        await _api.multipart('/requests/$_createdId/documents', fields: {'kind': u.kind}, files: [u.file]);
        setState(() => u.state = 'Uploaded');
      } catch (e) {
        setState(() {
          u.state = 'Failed';
          u.error = errorText(e);
        });
      }
    }
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _submitting = true;
    });
    try {
      if (_createdId == null) {
        final r = await _api.post('/requests', headers: {'Idempotency-Key': _key}, body: {
          'requestType': _type,
          'dailyVolumeMl': num.parse(_qty.text.trim()),
          'durationDays': int.parse(_days.text.trim()),
          if (_type == 'Inpatient') 'facility': _facility.text.trim(),
          if (_type == 'Inpatient') 'ward': _ward.text.trim(),
          if (num.tryParse(_weight.text.trim()) != null) 'weightKg': num.parse(_weight.text.trim()),
          if (_diagnosis.text.trim().isNotEmpty) 'diagnosis': _diagnosis.text.trim(),
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        });
        _createdId = '${mapOf(r.data)['_id']}';
        _uploads = [for (final e in _files.entries) if (e.value != null) _Upload(e.key, e.value!)];
      }
      await _uploadAll();
      if (!mounted) return;
      if (_uploads.any((u) => u.state == 'Failed')) {
        setState(() => _error = 'Your request was submitted, but some documents did not upload. Retry them, or attach them later from the request.');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Request submitted. You will be notified of every update.')));
        milkLinkGo(context, myRequestPath(_createdId));
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String? _weightError(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final n = num.tryParse(t);
    return n == null || n < 0.2 || n > 30 ? 'Enter a weight between 0.2 and 30 kg' : null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _gate,
      builder: (context, snap) {
        if (snap.hasError) return ListView(padding: const EdgeInsets.all(16), children: [ErrorBanner(errorText(snap.error!))]);
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final el = snap.data!;
        final open = el['openRequest'] is Map ? mapOf(el['openRequest']) : null;
        if (_createdId == null && open != null) {
          return ListView(children: [
            StatusCard(
              title: 'You already have an open request',
              status: requestLabel(open['status']),
              tone: statusTone('${open['status']}'),
              message: 'Request ${open['requestNumber']} is still open. You can have one open request at a time.',
              action: 'Track my request',
              // Opens that request, as on the website.
              onAction: () => milkLinkGo(context, myRequestPath(open['_id'])),
            ),
          ]);
        }
        if (_createdId == null && el['canRequest'] != true) {
          return ListView(children: [
            StatusCard(
              title: 'You cannot request milk yet',
              icon: Icons.lock_outline,
              message: [
                for (final r in (el['reasons'] as List? ?? const [])) '• $r.',
                'The Human Milk Bank assesses your child and sets the quantity you may request. '
                    'Contact the milk bank if you think this is a mistake. Walk-in requests are not accepted.',
              ].join('\n'),
              action: 'View my assessment',
              onAction: () => milkLinkGo(context, Modules.assessment.path),
            ),
            Inset(OutlinedButton(
              style: wideOutlined,
              onPressed: () => milkLinkGo(context, Modules.myApplication.path),
              child: const Text('View my application'),
            )),
          ]);
        }
        if (_createdId != null) return _afterSubmit();
        return _form(el);
      },
    );
  }

  /// After the request exists: upload results, retry, and a link to the request.
  Widget _afterSubmit() {
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      if (_error != null) Inset(ErrorBanner(_error!)),
      SectionCard(
        title: 'Documents',
        child: Column(children: [
          for (final u in _uploads)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(u.file.mimeType == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
              title: Text(u.file.filename, overflow: TextOverflow.ellipsis),
              subtitle: Text('${requestDocumentKinds[u.kind]}${u.error == null ? '' : ' · ${u.error}'}'),
              trailing: u.state == 'Uploading'
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : StatusBadge(u.state),
            ),
        ]),
      ),
      if (_uploads.any((u) => u.state == 'Failed'))
        Inset(FilledButton.icon(
          style: wideButton,
          onPressed: _submitting ? null : _submit,
          icon: const Icon(Icons.refresh),
          label: Text(_submitting ? 'Uploading…' : 'Retry failed uploads'),
        )),
      Inset(OutlinedButton(style: wideOutlined, onPressed: () => milkLinkGo(context, myRequestPath(_createdId)), child: const Text('Go to my request'))),
    ]);
  }

  Widget _form(Map<String, dynamic> el) {
    final rec = mapOf(el['recipient']);
    final a = mapOf(el['assessment']);
    final child = mapOf(rec['child']);
    final g = mapOf(rec['guardian']);
    final available = (el['availableMl'] as num?) ?? 0;
    final sufficient = el['sufficient'] == true;
    return StepForm(
      submitLabel: 'Submit request',
      submitting: _submitting,
      error: _error,
      onSubmit: _submit,
      steps: [
        FormStep(
          title: 'Your details',
          subtitle: 'From your recipient record. Contact the Human Milk Bank to correct them.',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FactList([
              ('Recipient code', rec['recipientCode']?.toString()),
              ('Parent / guardian', [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ')),
              ('Contact number', g['contactNumber']?.toString()),
              ('Child', child['name']?.toString()),
              ('Date of birth', day(child['dateOfBirth'])),
              ('Assessed quantity', ml(a['assessedQuantityMl'])),
              ('Assessment period', '${day(a['periodStart'])} to ${day(a['periodEnd'])}'),
              ('Released milk available now', formatMl(available)),
            ]),
            if (!sufficient)
              const InfoBanner('Available milk is below your assessed quantity. You may still submit; your request stays Pending until milk is reserved.',
                  icon: Icons.hourglass_bottom),
          ]),
        ),
        FormStep(
          title: 'Request type',
          subtitle: 'For ${child['name'] ?? 'your child'} · ${rec['recipientCode']}',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            RadioGroup<String>(
              groupValue: _type,
              onChanged: (v) => setState(() => _type = v ?? _type),
              child: const Column(children: [
                RadioListTile<String>(value: 'Outpatient', title: Text('Outpatient'), subtitle: Text('The baby is at home.')),
                RadioListTile<String>(value: 'Inpatient', title: Text('Inpatient'), subtitle: Text('The baby is in a hospital.')),
              ]),
            ),
            if (_type == 'Inpatient') ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _facility,
                maxLength: 150,
                decoration: const InputDecoration(labelText: 'Hospital / facility *'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the facility' : null,
              ),
              TextFormField(
                controller: _ward,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Ward *'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter the ward' : null,
              ),
            ],
          ]),
        ),
        FormStep(
          title: 'Details',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (a.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InfoBanner('Assessed quantity: ${ml(a['assessedQuantityMl'])} (${day(a['periodStart'])} to ${day(a['periodEnd'])}). '
                    'The milk bank reviews your request against it.'),
              ),
            TextFormField(
              controller: _qty,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Requested volume per day (mL) *'),
              validator: (v) => (num.tryParse((v ?? '').trim()) ?? 0) > 0 ? null : 'Enter the daily volume in mL',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _days,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Number of days *'),
              // Same range as the website and the API.
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n < 1 || n > 90 ? 'Enter 1 to 90 days' : null;
              },
            ),
            const SizedBox(height: 8),
            Text('Total requested: ${_totalText()} (daily volume × days)', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 12),
            TextFormField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: "Baby's current weight in kg (optional)"),
              validator: _weightError,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _diagnosis,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Diagnosis or reason, as written by the doctor (optional)', alignLabelWithHint: true),
            ),
            TextFormField(controller: _notes, maxLength: 1000, decoration: const InputDecoration(labelText: 'Notes for the Human Milk Bank (optional)')),
            if (!sufficient)
              const InfoBanner('Milk is short right now. Your request stays Pending until the milk bank can reserve milk.'),
          ]),
          check: () => requestFormError(type: _type, daily: _qty.text, days: _days.text, facility: _facility.text, ward: _ward.text),
        ),
        FormStep(
          title: 'Documents',
          subtitle: 'Attach the doctor\'s prescription and clinical abstract. The milk bank reviews them before reserving milk. '
              'PDF, JPG, PNG or WEBP, up to 10 MB each.',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final e in requestDocumentKinds.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: UploadTile(
                  label: e.value,
                  file: _files[e.key],
                  helper: e.key == 'others' ? 'Optional' : 'Needed for review',
                  onChanged: (f) => setState(() => _files[e.key] = f),
                ),
              ),
            Text('You can attach more documents later from the request.', style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        FormStep(
          title: 'Review and submit',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FactList([
              ('Request type', _type),
              if (_type == 'Inpatient') ('Facility and ward', '${_facility.text.trim()} · ${_ward.text.trim()}'),
              ('Per day', ml(num.tryParse(_qty.text.trim()))),
              ('Days', _days.text.trim()),
              ('Total requested', _totalText()),
              ("Baby's weight", _weight.text.trim().isEmpty ? null : '${_weight.text.trim()} kg'),
              ('Diagnosis or reason', _diagnosis.text.trim()),
              ('Notes', _notes.text.trim()),
              ('Documents', [for (final e in _files.entries) if (e.value != null) requestDocumentKinds[e.key]].join(', ')),
            ]),
            const Text('Staff review the request against the current assessment. You will be notified of every update.'),
          ]),
        ),
      ],
    );
  }
}
