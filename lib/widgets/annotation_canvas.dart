import 'package:flutter/material.dart';

enum AnnotationTool { pen, highlighter, autoFade, laser, spotlight, eraser }

class InkPoint {
  /// Normalized coordinates (0..1) inside the fitted laptop screen rect.
  final Offset norm;
  final double pressure;

  const InkPoint(this.norm, this.pressure);
}

class InkStroke {
  final String id;
  final List<InkPoint> points;
  final Color color;
  final double baseWidth;
  final bool isHighlighter;
  final bool autoFade;
  final int finishedAtMs;

  const InkStroke({
    required this.id,
    required this.points,
    required this.color,
    required this.baseWidth,
    this.isHighlighter = false,
    this.autoFade = false,
    this.finishedAtMs = 0,
  });

  InkStroke copyWith({
    List<InkPoint>? points,
    int? finishedAtMs,
  }) =>
      InkStroke(
        id: id,
        points: points ?? this.points,
        color: color,
        baseWidth: baseWidth,
        isHighlighter: isHighlighter,
        autoFade: autoFade,
        finishedAtMs: finishedAtMs ?? this.finishedAtMs,
      );
}

class LaserTrailSample {
  final Offset norm;
  final int tsMs;

  const LaserTrailSample(this.norm, this.tsMs);
}

class BullseyePing {
  final Offset norm;
  final Color color;
  final int startedAtMs;

  const BullseyePing(this.norm, this.color, this.startedAtMs);
}

class AnnotationOverlayPainter extends CustomPainter {
  final Rect fittedRect;
  final List<InkStroke> strokes;
  final InkStroke? activeStroke;
  final Offset? laserNorm;
  final bool isSpotlight;
  final Color laserColor;
  final List<LaserTrailSample> laserTrail;
  final List<BullseyePing> pings;
  final int nowMs;

  const AnnotationOverlayPainter({
    required this.fittedRect,
    required this.strokes,
    this.activeStroke,
    this.laserNorm,
    this.isSpotlight = false,
    this.laserColor = const Color(0xFFFF3B30),
    this.laserTrail = const [],
    this.pings = const [],
    this.nowMs = 0,
  });

  Offset _toCanvas(Offset norm) => Offset(
        fittedRect.left + norm.dx.clamp(0.0, 1.0) * fittedRect.width,
        fittedRect.top + norm.dy.clamp(0.0, 1.0) * fittedRect.height,
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (fittedRect.width <= 1 || fittedRect.height <= 1) return;
    canvas.save();
    canvas.clipRect(fittedRect);

    // 1. Spotlight dimmer (eased multi-stop radial cutout)
    if (laserNorm != null && isSpotlight) {
      final center = _toCanvas(laserNorm!);
      final radius = (fittedRect.shortestSide * 0.22).clamp(44.0, 160.0);
      final grad = RadialGradient(
        colors: [
          Colors.black.withValues(alpha: 0.0),
          Colors.black.withValues(alpha: 0.14),
          Colors.black.withValues(alpha: 0.44),
          Colors.black.withValues(alpha: 0.62),
        ],
        stops: const [0.0, 0.55, 0.82, 1.0],
      );
      final rect = Rect.fromCircle(center: center, radius: radius * 1.15);
      // Fill outside + radial cutout cleanly via saveLayer
      final dimPaint = Paint()..color = Colors.black.withValues(alpha: 0.58);
      canvas.saveLayer(fittedRect, Paint());
      canvas.drawRect(fittedRect, dimPaint);
      final cutPaint = Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = grad.createShader(rect);
      canvas.drawRect(fittedRect, cutPaint);
      canvas.restore();

      final ring = Paint()
        ..color = Colors.white.withValues(alpha: 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(center, radius * 0.82, ring);
    }

    // 2. Ink strokes (with optional 3s auto-fade)
    for (final s in strokes) {
      double alphaMul = 1.0;
      if (s.autoFade && s.finishedAtMs > 0 && nowMs > 0) {
        final age = nowMs - s.finishedAtMs;
        if (age > 2600) {
          alphaMul = (1.0 - (age - 2600) / 700.0).clamp(0.0, 1.0);
          if (alphaMul <= 0.01) continue;
        }
      }
      _drawStroke(canvas, s, alphaMul);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, activeStroke!, 1.0);
    }

    // 3. Laser comet trail
    if (laserTrail.length > 1 && !isSpotlight) {
      for (var i = 1; i < laserTrail.length; i++) {
        final a = laserTrail[i - 1];
        final b = laserTrail[i];
        final life = nowMs > 0 ? (1.0 - (nowMs - b.tsMs) / 240.0).clamp(0.0, 1.0) : (i / laserTrail.length);
        if (life <= 0.02) continue;
        final p = Paint()
          ..color = laserColor.withValues(alpha: life * 0.55)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = (life * 7.5).clamp(1.5, 8.0);
        canvas.drawLine(_toCanvas(a.norm), _toCanvas(b.norm), p);
      }
    }

    // 4. Laser head dot
    if (laserNorm != null) {
      final pt = _toCanvas(laserNorm!);
      final glow = Paint()
        ..color = laserColor.withValues(alpha: 0.36)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
      canvas.drawCircle(pt, 16, glow);
      canvas.drawCircle(pt, 5.5, Paint()..color = laserColor);
      canvas.drawCircle(pt, 2.3, Paint()..color = Colors.white);
    }

    // 5. Bullseye click ping rings
    for (final pg in pings) {
      final elapsed = (nowMs - pg.startedAtMs).clamp(0, 600);
      final t = elapsed / 580.0;
      if (t >= 1.0) continue;
      final easeOut = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t);
      final c = _toCanvas(pg.norm);
      final r1 = 6.0 + easeOut * 34.0;
      final r2 = 3.0 + easeOut * 20.0;
      canvas.drawCircle(
        c,
        r1,
        Paint()
          ..color = pg.color.withValues(alpha: (1.0 - t) * 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
      canvas.drawCircle(
        c,
        r2,
        Paint()
          ..color = pg.color.withValues(alpha: (1.0 - t) * 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    canvas.restore();
  }

  void _drawStroke(Canvas canvas, InkStroke s, double alphaMul) {
    if (s.points.isEmpty) return;
    final baseAlpha = s.isHighlighter ? 0.34 : 0.96;
    final paint = Paint()
      ..color = s.color.withValues(alpha: (baseAlpha * alphaMul).clamp(0.0, 1.0))
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (s.points.length == 1) {
      final p0 = s.points.first;
      final w = s.baseWidth * (0.55 + p0.pressure.clamp(0.1, 1.0) * 0.9);
      final r = (s.isHighlighter ? w * 1.6 : w * 0.5).clamp(1.5, 24.0);
      canvas.drawCircle(_toCanvas(p0.norm), r, paint..style = PaintingStyle.fill);
      return;
    }

    final path = Path();
    final first = _toCanvas(s.points.first.norm);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < s.points.length - 1; i++) {
      final cur = _toCanvas(s.points[i].norm);
      final next = _toCanvas(s.points[i + 1].norm);
      path.quadraticBezierTo(cur.dx, cur.dy, (cur.dx + next.dx) * 0.5, (cur.dy + next.dy) * 0.5);
    }
    final last = _toCanvas(s.points.last.norm);
    path.lineTo(last.dx, last.dy);
    paint.strokeWidth = s.isHighlighter ? s.baseWidth * 3.2 : s.baseWidth;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant AnnotationOverlayPainter oldDelegate) => true;
}
