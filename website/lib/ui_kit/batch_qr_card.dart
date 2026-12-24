import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'label_print.dart';

String _esc(String s) => const HtmlEscape().convert(s);

/// Staff who may print batch labels: those who handle batches or storage.
bool canPrintBatchLabel(AppUser u) => u.canDo('batches', 'edit') || u.can(const ['storage.manage']);

/// Prints a batch QR label: QR image plus batch number, volume and expiry. No
/// donor or laboratory details are printed. [batch] and [qr] are fetched when
/// not given (e.g. from the inventory screen); the server checks batches:view.
/// Call it straight from a click handler: the print window opens before any
/// network request, so pop-up blockers allow it.
Future<void> printBatchLabel(BuildContext context, ApiClient api, String batchId,
    {Map<String, dynamic>? batch, Map<String, dynamic>? qr}) async {
  final messenger = ScaffoldMessenger.of(context);
  final win = openLabelWindow();
  if (win == null) {
    messenger.showSnackBar(const SnackBar(content: Text('Allow pop-ups for MilkLink to print the label.')));
    return;
  }
  try {
    final q = qr ?? await fetchBatchQr(api, batchId);
    final b = batch ?? Map<String, dynamic>.from((await api.get('/batches/$batchId')).data as Map);
    final png = await QrPainter(data: '${q['payload']}', version: QrVersions.auto, gapless: true).toImageData(600);
    if (png == null) throw StateError('QR image failed');
    final img = base64Encode(png.buffer.asUint8List());
    final exp = b['expiration'];
    final expires = exp is Map ? exp['expirationDate'] : null;
    final lines = [
      _esc('${b['batchNumber'] ?? q['batchNumber'] ?? ''}'),
      _esc(formatMl(b['totalVolumeMl'] ?? 0)),
      if (expires != null) _esc('Expires ${formatDate(parseDate(expires))}'),
    ];
    win.write('<!DOCTYPE html><html><head><meta charset="utf-8"><title>${lines.first}</title>'
        '<style>@page{size:auto;margin:8mm}body{font-family:sans-serif;margin:0;text-align:center}'
        '.label{display:inline-block;border:1px solid #999;padding:8px 12px}'
        'img{width:48mm;height:48mm}h1{font-size:16pt;margin:4px 0}p{margin:2px 0;font-size:11pt}</style></head>'
        '<body onload="window.focus();window.print()"><div class="label">'
        '<img src="data:image/png;base64,$img" alt="Batch QR code">'
        '<h1>${lines.first}</h1>${lines.skip(1).map((l) => '<p>$l</p>').join()}'
        '<p style="font-size:8pt;color:#555">MilkLink milk batch</p></div></body></html>');
  } catch (e) {
    win.close();
    messenger.showSnackBar(SnackBar(content: Text('Could not print the label: ${errorText(e)}')));
  }
}

/// A milk batch's QR code, shown on the batch details page. It holds only a
/// random token set when the batch was created, and it never changes, so
/// printed labels stay valid through every processing and storage stage.
/// Staff with [canPrint] can print a label (QR, batch number, volume, expiry).
class BatchQrCard extends StatefulWidget {
  const BatchQrCard({super.key, required this.api, required this.batch, this.canPrint = false, this.size = 160});
  final ApiClient api;

  /// The batch as returned by GET /batches/:id (for the label text).
  final Map<String, dynamic> batch;
  final bool canPrint;
  final double size;

  @override
  State<BatchQrCard> createState() => _BatchQrCardState();
}

class _BatchQrCardState extends State<BatchQrCard> {
  Map<String, dynamic>? _qr;
  String? _error;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    fetchBatchQr(widget.api, '${widget.batch['_id']}').then((q) {
      if (mounted) setState(() => _qr = q);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load the QR code.');
    });
  }

  Future<void> _print() async {
    setState(() => _printing = true);
    await printBatchLabel(context, widget.api, '${widget.batch['_id']}', batch: widget.batch, qr: _qr);
    if (mounted) setState(() => _printing = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _qr;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (_error != null)
        Text(_error!, style: TextStyle(color: theme.colorScheme.error))
      else if (q == null)
        SizedBox(width: widget.size, height: widget.size, child: const Center(child: CircularProgressIndicator()))
      else ...[
        Semantics(
          label: 'Batch QR code',
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(8),
            // Tight box: QrImageView builds with a LayoutBuilder, which cannot report
            // intrinsic sizes (dialogs measure them). The box answers instead.
            child: SizedBox.square(
                dimension: widget.size, child: QrImageView(data: '${q['payload']}', size: widget.size, backgroundColor: Colors.white)),
          ),
        ),
        const SizedBox(height: 6),
        Text('Scan with the MilkLink app to open this batch. The code stays the same for the whole batch lifecycle.',
            style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
        if (widget.canPrint) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _printing ? null : _print,
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Print batch label'),
          ),
        ],
      ],
    ]);
  }
}
