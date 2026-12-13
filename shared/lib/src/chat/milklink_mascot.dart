import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/milklink_colors.dart';

/// Visual state of the MilkLink Assistant mascot.
enum MascotMood {
  idle,
  greeting,
  listening,
  thinking,
  happy,
  concerned,
}

/// Animated milk-drop mascot for the MilkLink Assistant.
///
/// Rendered with [CustomPainter] so it stays crisp at any size on both mobile
/// and web, and respects [MediaQuery.disableAnimationsOf].
class MilkLinkMascot extends StatefulWidget {
  const MilkLinkMascot({
    super.key,
    this.mood = MascotMood.idle,
    this.size = 40,
  });

  final MascotMood mood;
  final double size;

  @override
  State<MilkLinkMascot> createState() => _MilkLinkMascotState();
}

class _MilkLinkMascotState extends State<MilkLinkMascot> with TickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  late final AnimationController _reaction = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  @override
  void initState() {
    super.initState();
    if (widget.mood == MascotMood.greeting || widget.mood == MascotMood.happy) {
      _reaction.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(MilkLinkMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood &&
        (widget.mood == MascotMood.greeting || widget.mood == MascotMood.happy)) {
      _reaction.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _reaction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _MascotPainter(
            mood: widget.mood,
            phase: 0,
            reaction: 0,
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([_loop, _reaction]),
      builder: (context, _) {
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _MascotPainter(
              mood: widget.mood,
              phase: _loop.value,
              reaction: _reaction.value,
            ),
          ),
        );
      },
    );
  }
}

class _MascotPainter extends CustomPainter {
  const _MascotPainter({
    required this.mood,
    required this.phase,
    required this.reaction,
  });

  final MascotMood mood;
  final double phase;
  final double reaction;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final t = phase * 2 * math.pi;

    // Subtle vertical float/bounce depending on mood.
    double dy = 0;
    double tilt = 0;
    if (mood == MascotMood.thinking) {
      dy = -math.sin(t * 2).abs() * h * 0.05;
      tilt = math.sin(t * 2) * 0.06;
    } else if (mood == MascotMood.greeting || mood == MascotMood.happy) {
      dy = -math.sin(reaction * math.pi) * h * 0.09;
    } else if (mood == MascotMood.listening) {
      tilt = -0.05;
      dy = math.sin(t) * h * 0.02;
    } else if (mood == MascotMood.idle) {
      dy = math.sin(t) * h * 0.03;
    }

    canvas.save();
    canvas.translate(w / 2, h / 2 + dy);
    canvas.rotate(tilt);
    canvas.translate(-w / 2, -h / 2);

    // Soft circular badge behind the milk drop.
    final bgPaint = Paint()
      ..color = MilkLinkColors.lightBlue.withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(w * 0.5, h * 0.52), w * 0.44, bgPaint);

    // Milk drop body.
    final dropPath = Path()
      ..moveTo(w * 0.5, h * 0.12)
      ..cubicTo(w * 0.68, h * 0.34, w * 0.80, h * 0.52, w * 0.80, h * 0.66)
      ..cubicTo(w * 0.80, h * 0.82, w * 0.67, h * 0.90, w * 0.50, h * 0.90)
      ..cubicTo(w * 0.33, h * 0.90, w * 0.20, h * 0.82, w * 0.20, h * 0.66)
      ..cubicTo(w * 0.20, h * 0.52, w * 0.32, h * 0.34, w * 0.50, h * 0.12)
      ..close();

    final dropPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, MilkLinkColors.mascotHighlight],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(dropPath, dropPaint);

    final outlinePaint = Paint()
      ..color = MilkLinkColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.045).clamp(1.2, 2.5);
    canvas.drawPath(dropPath, outlinePaint);

    // Subtle royal-blue highlight on the left curve.
    final shinePaint = Paint()
      ..color = MilkLinkColors.lightBlue.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (w * 0.04).clamp(1.0, 2.0);
    final shinePath = Path()
      ..moveTo(w * 0.33, h * 0.50)
      ..quadraticBezierTo(w * 0.28, h * 0.61, w * 0.31, h * 0.71);
    canvas.drawPath(shinePath, shinePaint);

    // Eyes.
    final blink = mood != MascotMood.concerned && phase > 0.92;
    final eyeLookX = mood == MascotMood.thinking ? math.sin(t * 2) * w * 0.03 : 0.0;
    final eyeY = h * 0.60;
    final leftEyeX = w * 0.40 + eyeLookX;
    final rightEyeX = w * 0.60 + eyeLookX;
    final eyePaint = Paint()..color = MilkLinkColors.navy;

    if (blink) {
      final lidPaint = Paint()
        ..color = MilkLinkColors.navy
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (w * 0.045).clamp(1.2, 2.2);
      canvas.drawLine(Offset(leftEyeX - w * 0.04, eyeY), Offset(leftEyeX + w * 0.04, eyeY), lidPaint);
      canvas.drawLine(Offset(rightEyeX - w * 0.04, eyeY), Offset(rightEyeX + w * 0.04, eyeY), lidPaint);
    } else if (mood == MascotMood.happy) {
      final arcPaint = Paint()
        ..color = MilkLinkColors.navy
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (w * 0.045).clamp(1.2, 2.2);
      canvas.drawArc(Rect.fromCenter(center: Offset(leftEyeX, eyeY + h * 0.01), width: w * 0.09, height: h * 0.07), math.pi, math.pi, false, arcPaint);
      canvas.drawArc(Rect.fromCenter(center: Offset(rightEyeX, eyeY + h * 0.01), width: w * 0.09, height: h * 0.07), math.pi, math.pi, false, arcPaint);
    } else {
      final r = (w * 0.048).clamp(1.5, 3.2);
      canvas.drawCircle(Offset(leftEyeX, eyeY), r, eyePaint);
      canvas.drawCircle(Offset(rightEyeX, eyeY), r, eyePaint);
    }

    // Mouth.
    final mouthPaint = Paint()
      ..color = MilkLinkColors.navy
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (w * 0.045).clamp(1.2, 2.2);

    if (mood == MascotMood.concerned) {
      final path = Path()
        ..moveTo(w * 0.43, h * 0.74)
        ..quadraticBezierTo(w * 0.50, h * 0.70, w * 0.57, h * 0.74);
      canvas.drawPath(path, mouthPaint);
    } else if (mood == MascotMood.thinking) {
      canvas.drawCircle(Offset(w * 0.50, h * 0.72), (w * 0.032).clamp(1.2, 2.2), eyePaint);
    } else {
      final smileDepth = mood == MascotMood.happy ? h * 0.78 : h * 0.75;
      final path = Path()
        ..moveTo(w * 0.42, h * 0.70)
        ..quadraticBezierTo(w * 0.50, smileDepth, w * 0.58, h * 0.70);
      canvas.drawPath(path, mouthPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_MascotPainter oldDelegate) =>
      oldDelegate.mood != mood || oldDelegate.phase != phase || oldDelegate.reaction != reaction;
}
