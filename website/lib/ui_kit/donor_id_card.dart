import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Donor identification card laid out like a government ID: header band,
/// photo, MilkLink donor ID number, masked name and the donor's permanent QR
/// code. Personal information is hidden by default; authorized staff reveal it
/// with "View Personal Information", which the server checks (donors:view)
/// and audits. The details are kept in memory only and cleared on "Hide Details".
class DonorIdCard extends StatefulWidget {
  const DonorIdCard({super.key, required this.api, required this.donorId, this.canViewPersonal = false, this.width = 460});
  final ApiClient api;
  final String donorId;

  /// Whether to offer "View Personal Information" (the server re-checks).
  final bool canViewPersonal;
  final double width;

  @override
  State<DonorIdCard> createState() => _DonorIdCardState();
}

class _DonorIdCardState extends State<DonorIdCard> {
  Map<String, dynamic>? _card;
  Map<String, dynamic>? _personal;
  String? _error;
  bool _busy = true;
  bool _revealing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DonorIdCard old) {
    super.didUpdateWidget(old);
    if (old.donorId != widget.donorId) {
      _personal = null;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = await fetchDonorIdCard(widget.api, widget.donorId);
      if (mounted) setState(() => _card = c);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reveal() async {
    setState(() => _revealing = true);
    try {
      final p = await fetchDonorPersonalInfo(widget.api, widget.donorId);
      if (mounted) setState(() => _personal = p);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.status == 404 ? 'You are not allowed to view this donor\'s personal information.' : e.message)));
      }
    } finally {
      if (mounted) setState(() => _revealing = false);
    }
  }

  void _hide() => setState(() => _personal = null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_busy) return SizedBox(width: widget.width, height: 220, child: const Center(child: CircularProgressIndicator()));
    if (_error != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 18), label: const Text('Try again')),
      ]);
    }
    final c = _card!;
    final face = c['card'] is Map ? Map<String, dynamic>.from(c['card'] as Map) : <String, dynamic>{};
    final photo = face['photo'] is Map ? '${(face['photo'] as Map)['url']}' : null;
    final name = '${face['displayName'] ?? face['maskedName'] ?? '—'}';
    final issued = parseDate(c['issuedAt']);
    final p = _personal;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.width),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Header band, as on an official ID.
          Container(
            color: theme.colorScheme.primary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Icon(Icons.badge_outlined, color: theme.colorScheme.onPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('PASIG CITY HUMAN MILK BANK', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onPrimary, letterSpacing: 1)),
                  Text('MilkLink Donor Identification', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Photo, only when available and authorized.
              Container(
                width: 92,
                height: 112,
                decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(6)),
                clipBehavior: Clip.antiAlias,
                child: photo != null
                    ? Image.network(photo, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.person, size: 48))
                    : Icon(Icons.person, size: 48, color: theme.colorScheme.outline),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('DONOR ID NO.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
                  SelectableText('${face['donorCode'] ?? '—'}', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
                  const SizedBox(height: 8),
                  Text('NAME', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
                  Text(name, style: theme.textTheme.titleSmall),
                  if (face['archived'] == true) ...[const SizedBox(height: 6), const Chip(label: Text('Archived'))],
                  if (issued != null) ...[
                    const SizedBox(height: 8),
                    Text('QR ISSUED', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
                    Text(formatDate(issued), style: theme.textTheme.bodySmall),
                  ],
                ]),
              ),
              Semantics(
                label: 'Donor QR code',
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(4),
                  // Tight box: QrImageView builds with a LayoutBuilder, which cannot report
                  // intrinsic sizes (dialogs measure them). The box answers instead.
                  child: SizedBox.square(
                      dimension: 104, child: QrImageView(data: '${c['payload']}', size: 104, backgroundColor: Colors.white)),
                ),
              ),
            ]),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: p == null
                ? Row(children: [
                    Expanded(
                      child: Text('Personal information is hidden.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
                    ),
                    if (widget.canViewPersonal)
                      FilledButton.tonalIcon(
                        onPressed: _revealing ? null : _reveal,
                        icon: _revealing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('View Personal Information'),
                      ),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _row(theme, 'Full name', p['fullName']),
                    _row(theme, 'Date of birth', p['dateOfBirth'] == null ? null : formatDate(parseDate(p['dateOfBirth']))),
                    _row(theme, 'Contact number', p['contactNumber']),
                    _row(theme, 'Email', p['email']),
                    _row(theme, 'Address', p['address'] is Map ? pickupAddressLine(Map<String, dynamic>.from(p['address'] as Map)) : null),
                    _row(theme, 'Donor type', p['donorType']),
                    _row(theme, 'Screening', p['eligibilityStatus'] == null ? null : statusLabel('${p['eligibilityStatus']}')),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(onPressed: _hide, icon: const Icon(Icons.visibility_off_outlined, size: 18), label: const Text('Hide Details')),
                    ),
                  ]),
          ),
        ]),
      ),
    );
  }

  Widget _row(ThemeData theme, String label, dynamic value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline))),
          Expanded(child: Text(value == null || '$value'.isEmpty ? '—' : '$value')),
        ]),
      );
}

/// A donation's permanent QR code (random token set when the collection was
/// recorded). It never contains the donation id, donor or volume.
class DonationQrCard extends StatefulWidget {
  const DonationQrCard({super.key, required this.api, required this.donationId, this.size = 140});
  final ApiClient api;
  final String donationId;
  final double size;

  @override
  State<DonationQrCard> createState() => _DonationQrCardState();
}

class _DonationQrCardState extends State<DonationQrCard> {
  Map<String, dynamic>? _qr;
  String? _error;

  @override
  void initState() {
    super.initState();
    fetchDonationQr(widget.api, widget.donationId).then((q) {
      if (mounted) setState(() => _qr = q);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load the QR code.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_error != null) return Text(_error!, style: TextStyle(color: theme.colorScheme.error));
    final q = _qr;
    if (q == null) return SizedBox(width: widget.size, height: widget.size, child: const Center(child: CircularProgressIndicator()));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: 'Donation QR code',
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.all(6),
          // Tight box: see the donor card above (LayoutBuilder has no intrinsic size).
          child: SizedBox.square(
              dimension: widget.size, child: QrImageView(data: '${q['payload']}', size: widget.size, backgroundColor: Colors.white)),
        ),
      ),
      const SizedBox(height: 4),
      Text('${q['donationCode'] ?? ''}', style: theme.textTheme.labelMedium),
    ]);
  }
}
