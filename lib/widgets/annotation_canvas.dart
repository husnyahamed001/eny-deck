import 'package:flutter/material.dart';

enum AnnotationTool { pen, highlighter, laser, eraser }

class InkPoint {
  final Offset offset;
  final double pressure;

  const InkPoint(this.offset, this.pressure);
}

class InkStroke {
  final List<InkPoint> points;
  final Color color;
  final double baseWidth;
  final bool isHighlighter;

  const InkStroke({
    required this.points,
    required this.color,
    required this.baseWidth,
    this.isHighlighter = false,
  });
}

class AnnotationOverlayPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final InkStroke? activeStroke;
  final Offset? laserPoint;

  const AnnotationOverlayPainter({
    required this.strokes,
    this.activeStroke,
    this.laserPoint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _drawStroke(canvas, s);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, activeStroke!);
    }
    if (laserPoint != null) {
      final glow = Paint()
        ..color = const Color(0xFFFF3B30).withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
      canvas.drawCircle(laserPoint!, 16, glow);
      final core = Paint()..color = const Color(0xFFFF3B30);
      canvas.drawCircle(laserPoint!, 5.5, core);
      final center = Paint()..color = Colors.white;
      canvas.drawCircle(laserPoint!, 2.2, center);
    }
  }

  void _drawStroke(Canvas canvas, InkStroke s) {
    if (s.points.length < 2) return;
    final paint = Paint()
      ..color = s.isHighlighter ? s.color.withValues(alpha: 0.32) : s.color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (var i = 1; i < s.points.length; i++) {
      final p0 = s.points[i - 1];
      final p1 = s.points[i];
      final w = s.baseWidth * (0.55 + p1.pressure.clamp(0.1, 1.0) * 0.9);
      paint.strokeWidth = s.isHighlighter ? w * 3.2 : w;
      canvas.drawLine(p0.offset, p1.offset, paint);
    }
  }

  @override
  bool shouldRepaint(covariant AnnotationOverlayPainter oldDelegate) => true;
}
