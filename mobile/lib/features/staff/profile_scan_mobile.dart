import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../components/mobile_records.dart';
import '../../ui_kit/donor_id_card.dart';

/// Staff scan of a MilkLink QR code: a donor or recipient profile, a donation
/// or a milk batch. Every code holds only a random token. The record is shown
/// only if the server confirms this staff account may view it (donors:view,
/// recipients:view, donations:view or batches:view); each scan is audited. A
/// donor scan shows the ID card face only: personal information stays hidden
/// until "View Personal Information" is pressed (a separate, audited request).
class ProfileScanMobile extends StatefulWidget {
  const ProfileScanMobile({super.key, required this.auth});
  final AuthController auth;

  /// Staff who may view donor or recipient records, donations or milk batches.
  static bool allowed(AppUser u) => u.isStaffAccount && u.can(const ['donors:view', 'recipients:view', 'donations:view', 'batches:view']);

  @override
  State<ProfileScanMobile> createState() => _ProfileScanMobileState();
}

class _ProfileScanMobileState extends State<ProfileScanMobile> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _profile;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || _profile != null) return;
    final value = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (value == null) return;
    final batch = isBatchQr(value);
    final donation = isDonationQr(value);
    if (!batch && !donation && !isProfileQr(value)) {
      setState(() => _error = 'This is not a MilkLink QR code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await _controller.stop();
    try {
      final p = batch
          ? await resolveBatchQr(widget.auth.api, value)
          : donation
              ? await resolveDonationQr(widget.auth.api, value)
              : await resolveProfileQr(widget.auth.api, value);
      if (mounted) setState(() => _profile = p);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.status == 404
            ? (batch
                ? 'No milk batch matches this code.'
                : donation
                    ? 'No donation matches this code.'
                    : 'No profile you are allowed to view matches this code.')
            : e.status == 403
                ? 'Your account may not view this record.'
                : e.message);
      }
      await _controller.start();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanAgain() async {
    setState(() {
      _profile = null;
      _error = null;
    });
    await _controller.start();
  }

  void _openRecord() {
    final p = _profile!;
    // The router replaces the id with a session handle (maskRecordIds); the
    // record page still asks the API, which checks permission again.
    final path = switch (p['kind']) {
      'batch' => '${Modules.batches.path}/${p['id']}',
      'donation' => '${Modules.donations.path}/${p['id']}',
      'donor' => '${Modules.donors.path}/${p['id']}',
      _ => '${Modules.recipients.path}/${p['id']}',
    };
    milkLinkGo(context, path);
  }

  bool get _canDonor => widget.auth.user!.canDo('donors', 'view');

  /// Opens the donor ID card with the controlled personal-information action.
  void _openDonorCard(String donorId) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Donor ID')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            DonorIdCard(api: widget.auth.api, donorId: donorId, canViewPersonal: _canDonor),
          ]),
        ),
      ));

  Widget _rows(List<(String, String)> rows) => Column(children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 130, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
              Expanded(child: Text(value)),
            ]),
          ),
      ]);

  /// Donation scan: reference, actual volume, collection date, stage, donor
  /// reference. Donor details only through the ID card's explicit action.
  Widget _donationCard(Map<String, dynamic> d) {
    final donor = mapOf(d['donor']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.water_drop_outlined),
            const SizedBox(width: 8),
            Expanded(child: Text('Donation ${d['donationCode']}', style: Theme.of(context).textTheme.titleMedium)),
          ]),
          const SizedBox(height: 8),
          _rows([
            ('Collected volume', donationVolumeText(d)),
            ('Collected', day(d['collectionDate'])),
            ('Stage', milkStageLabel(d['milkStage'])),
            ('State', inventoryStateLabel(d['inventoryState'])),
            ('Batch', '${mapOf(d['batch'])['batchNumber'] ?? 'Not assigned'}'),
            ('Donor reference', donorReferenceText(donor)),
          ]),
          if (_canDonor && donor['_id'] != null)
            TextButton.icon(
              onPressed: () => _openDonorCard('${donor['_id']}'),
              icon: const Icon(Icons.badge_outlined),
              label: const Text('Open donor ID card'),
            ),
        ]),
      ),
    );
  }

  Widget _profileCard(Map<String, dynamic> p) => Card(
        child: ListTile(
          leading: Icon(p['kind'] == 'donor' ? Icons.volunteer_activism_outlined : Icons.child_care_outlined),
          title: Text('${p['name'] ?? ''}'),
          subtitle: Text([
            '${p['code'] ?? ''}',
            p['kind'] == 'donor' ? 'Donor' : 'Recipient',
            if (p['childName'] != null) 'Child: ${p['childName']}',
            statusLabel('${p['status'] ?? ''}'),
            if (p['archived'] == true) 'Archived',
          ].where((s) => s.isNotEmpty).join(' · ')),
        ),
      );

  /// Batch summary from the server: references only, no lab values. Donor
  /// details only through each donor's ID card.
  Widget _batchCard(Map<String, dynamic> b) {
    final from = day(b['collectionDateFrom']), to = day(b['collectionDateTo']);
    final stage = b['milkStage']?.toString();
    final donors = ((b['donorReferences'] as List?) ?? const []).join(', ');
    final codes = ((b['donationCodes'] as List?) ?? const []).join(', ');
    final rows = <(String, String)>[
      ('Batch', '${b['batchNumber']}'),
      ('Total volume', ml(b['totalVolumeMl'])),
      ('Donations', '${b['donationCount'] ?? 0}${codes.isEmpty ? '' : ' · $codes'}'),
      ('Donor reference', donors.isEmpty ? '—' : donors),
      ('Collected', from == to ? from : '$from – $to'),
      ('Stage', stage == null ? '—' : '${milkStageLetters[stage] ?? ''}. ${statusLabel(stage)}'),
      ('Laboratory', statusLabel('${b['labStatus'] ?? 'Pending'}')),
      ('Pasteurization', statusLabel('${b['pasteurizationStatus'] ?? 'Pending'}')),
      ('Expires', b['expirationDate'] == null ? 'Not set' : '${day(b['expirationDate'])} · ${shelfLifeText(b['shelfLife'])}'),
      ('Batch status', statusLabel('${b['status'] ?? ''}')),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.science_outlined),
            const SizedBox(width: 8),
            Expanded(child: Text('Milk batch ${b['batchNumber']}', style: Theme.of(context).textTheme.titleMedium)),
          ]),
          const SizedBox(height: 8),
          _rows(rows),
          if (_canDonor)
            for (final dn in asMaps(b['donors']))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.badge_outlined),
                title: Text(donorReferenceText(dn)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openDonorCard('${dn['_id']}'),
              ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR code')),
      body: Column(children: [
        if (p == null)
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              MobileScanner(controller: _controller, onDetect: _onDetect),
              if (_busy) const ColoredBox(color: Colors.black45, child: Center(child: CircularProgressIndicator())),
            ]),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (p != null)
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              switch (p['kind']) {
                'batch' => _batchCard(p),
                'donation' => _donationCard(p),
                // Donor scan: ID card face only; personal details need an explicit, audited action.
                'donor' => DonorIdCard(api: widget.auth.api, donorId: '${p['id']}', canViewPersonal: _canDonor),
                _ => _profileCard(p),
              },
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _openRecord,
                icon: const Icon(Icons.open_in_new),
                label: Text(switch (p['kind']) {
                  'batch' => 'Open batch details',
                  'donation' => 'Open donation',
                  _ => 'Open record',
                }),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _scanAgain, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan another')),
            ]),
          ),
      ]),
    );
  }
}
