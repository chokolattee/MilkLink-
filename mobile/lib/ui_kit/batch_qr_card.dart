import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Prints a batch QR label through the Android print service: QR, batch
/// number, volume and expiry. No donor or laboratory details are printed; the
/// QR is drawn as vector from the batch's permanent payload. [batch] and [qr]
/// are fetched when not given (e.g. from the inventory screen). The server
/// checks batches:view on both requests.
Future<void> printBatchLabel(BuildContext context, ApiClient api, String batchId,
    {Map<String, dynamic>? batch, Map<String, dynamic>? qr}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final q = qr ?? await fetchBatchQr(api, batchId);
    final b = batch ?? Map<String, dynamic>.from((await api.get('/batches/$batchId')).data as Map);
    final number = '${b['batchNumber'] ?? q['batchNumber'] ?? ''}';
    final exp = b['expiration'];
    final expires = exp is Map ? parseDate(exp['expirationDate']) : null;
    final doc = pw.Document(title: number);
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(70 * PdfPageFormat.mm, 90 * PdfPageFormat.mm, marginAll: 5 * PdfPageFormat.mm),
      build: (_) => pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: '${q['payload']}', width: 50 * PdfPageFormat.mm, height: 50 * PdfPageFormat.mm),
        pw.SizedBox(height: 4),
        pw.Text(number, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        if (b['totalVolumeMl'] != null) pw.Text(formatMl(b['totalVolumeMl'])),
        if (expires != null) pw.Text('Expires ${formatDate(expires)}'),
        pw.SizedBox(height: 2),
        pw.Text('MilkLink milk batch', style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
      ]),
    ));
    await Printing.layoutPdf(name: 'Batch label $number', onLayout: (_) => doc.save());
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not print the label: ${errorText(e)}')));
  }
}

/// Staff who may print batch labels: those who handle batches or storage.
bool canPrintBatchLabel(AppUser u) => u.canDo('batches', 'edit') || u.can(const ['storage.manage']);

/// A milk batch's QR code. It holds only a random token set when the batch was
/// created; it never changes. Staff scan it to open the batch after an
/// authorized lookup. There is no "replace" action: the code stays the same
/// for the batch's whole lifecycle. Staff with [canPrint] can print a label
/// through the Android print service (same content as the website label).
class BatchQrCard extends StatefulWidget {
  const BatchQrCard({super.key, required this.api, required this.batchId, this.batch, this.canPrint = false, this.size = 180});
  final ApiClient api;
  final String batchId;

  /// The batch as returned by GET /batches/:id (volume and expiry for the label).
  final Map<String, dynamic>? batch;
  final bool canPrint;
  final double size;

  @override
  State<BatchQrCard> createState() => _BatchQrCardState();
}

class _BatchQrCardState extends State<BatchQrCard> {
  Map<String, dynamic>? _qr;
  String? _error;

  @override
  void initState() {
    super.initState();
    fetchBatchQr(widget.api, widget.batchId).then((q) {
      if (mounted) setState(() => _qr = q);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load the QR code.');
    });
  }

  bool _printing = false;

  Future<void> _print() async {
    setState(() => _printing = true);
    await printBatchLabel(context, widget.api, widget.batchId, batch: widget.batch, qr: _qr);
    if (mounted) setState(() => _printing = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _qr;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Batch QR code', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Scan with the MilkLink app to open this batch.', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
          const SizedBox(height: 12),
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
            Text('${q['batchNumber'] ?? ''}', style: theme.textTheme.titleSmall),
            if (widget.canPrint) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _printing ? null : _print,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Print batch label'),
              ),
            ],
          ],
        ]),
      ),
    );
  }
}
