import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// A profile QR code. It holds only a random token; staff need an authorized
/// lookup to open the profile. Without [donorId] or [recipientId] it is the
/// signed-in donor's or recipient's own code; with one, staff see that
/// profile's permanent code.
class ProfileQrCard extends StatefulWidget {
  const ProfileQrCard({super.key, required this.api, this.size = 200, this.donorId, this.recipientId});
  final ApiClient api;
  final double size;
  final String? donorId;
  final String? recipientId;

  bool get _staffView => donorId != null || recipientId != null;

  @override
  State<ProfileQrCard> createState() => _ProfileQrCardState();
}

class _ProfileQrCardState extends State<ProfileQrCard> {
  String? _payload;
  String? _error;
  bool _busy = true;
  bool _noAccount = false; // staff view of a donor without an account: nothing to retry

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Loads the permanent code. Reloading only redraws the same code.
  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final donorId = widget.donorId, recipientId = widget.recipientId;
      final payload = donorId != null
          ? await fetchDonorProfileQr(widget.api, donorId)
          : recipientId != null
              ? await fetchRecipientProfileQr(widget.api, recipientId)
              : await fetchMyProfileQr(widget.api);
      if (mounted) setState(() => _payload = payload);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
      _noAccount = widget._staffView && e.status == 404;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              widget.donorId != null
                  ? 'Donor QR code'
                  : widget.recipientId != null
                      ? 'Recipient QR code'
                      : 'My MilkLink QR code',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
              widget._staffView
                  ? 'The ${widget.donorId != null ? 'donor' : 'recipient'}\'s permanent code. Scanning it opens this profile.'
                  : 'Show this to milk bank staff so they can open your profile.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center),
          const SizedBox(height: 12),
          if (_busy)
            SizedBox(width: widget.size, height: widget.size, child: const Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Text(_error!, style: TextStyle(color: theme.colorScheme.error))
          else if (_payload != null)
            Semantics(
              label: 'Profile QR code',
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                // Tight box: QrImageView builds with a LayoutBuilder, which cannot report
                // intrinsic sizes (dialogs measure them). The box answers instead.
                child: SizedBox.square(
                    dimension: widget.size, child: QrImageView(data: _payload!, size: widget.size, backgroundColor: Colors.white)),
              ),
            ),
          // QR codes are permanent; there is no replace. A failed load can be
          // retried, which shows the same code again.
          if (_error != null && !_noAccount) ...[
            const SizedBox(height: 8),
            TextButton.icon(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh, size: 18), label: const Text('Try again')),
          ],
        ]),
      ),
    );
  }
}
