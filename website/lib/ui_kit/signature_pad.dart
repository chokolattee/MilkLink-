import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';


/// Records strokes from touch, mouse or trackpad and exports them as a PNG.
class SignatureController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];
  Size _size = Size.zero;

  List<List<Offset>> get strokes => _strokes;
  bool get isEmpty => _strokes.every((s) => s.length < 2);

  void _start(Offset p) {
    _strokes.add([p]);
    notifyListeners();
  }

  void _extend(Offset p) {
    if (_strokes.isEmpty) return;
    _strokes.last.add(p);
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  /// Renders the strokes in black on a transparent background, cropped to the pad.
  Future<Uint8List?> toPng({double pixelRatio = 2}) async {
    if (isEmpty || _size == Size.zero) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    _SignaturePainter(_strokes, Colors.black).paint(canvas, _size);
    final image = await recorder.endRecording().toImage((_size.width * pixelRatio).ceil(), (_size.height * pixelRatio).ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

class SignaturePad extends StatelessWidget {
  const SignaturePad({super.key, required this.controller, this.height = 180});
  final SignatureController controller;
  final double height;

  @override
  Widget build(BuildContext context) {
    // No LayoutBuilder: the pad sits in AlertDialogs, which ask their content
    // for intrinsic sizes ("LayoutBuilder does not support returning intrinsic
    // dimensions"). The painter records the laid-out size instead.
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: MilkLinkColors.secondary, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        // The pad claims every drag so the page does not scroll while signing.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => controller._start(d.localPosition),
          onPanUpdate: (d) {
            final p = d.localPosition;
            final s = controller._size;
            if (p.dx >= 0 && p.dy >= 0 && p.dx <= s.width && p.dy <= s.height) controller._extend(p);
          },
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, __) => CustomPaint(
              size: Size.infinite,
              painter: _SignaturePainter(controller.strokes, MilkLinkColors.heading, onSize: (s) => controller._size = s),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes, this.color, {this.onSize});
  final List<List<Offset>> strokes;
  final Color color;
  final ValueChanged<Size>? onSize;

  @override
  void paint(Canvas canvas, Size size) {
    onSize?.call(size);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (var i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx, s[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter old) => true;
}
