import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/deck_themes.dart';
import 'motion_kit.dart';

class TelemetryRing extends StatelessWidget {
  final double progress; // 0.0 .. 1.0
  final String valueText;
  final num? numericValue;
  final String valueSuffix;
  final bool reduceMotion;
  final String label;
  final String? subLabel;
  final Color color;
  final DeckPalette palette;
  final double size;

  const TelemetryRing({
    super.key,
    required this.progress,
    required this.valueText,
    required this.label,
    required this.color,
    required this.palette,
    this.numericValue,
    this.valueSuffix = '%',
    this.reduceMotion = false,
    this.subLabel,
    this.size = 78,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: clamped),
          duration: reduceMotion ? Duration.zero : DeckMotion.springStandard,
          curve: DeckMotion.smoothCurve,
          builder: (context, val, _) {
            final textStyle = TextStyle(
              fontSize: size * 0.21,
              fontWeight: FontWeight.w800,
              color: palette.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            return SizedBox(
              width: size,
              height: size,
              child: CustomPaint(
                painter: _RingPainter(
                  progress: val,
                  activeColor: color,
                  trackColor: palette.subtleBg,
                  strokeWidth: size * 0.095,
                ),
                child: Center(
                  child: numericValue != null
                      ? OdometerNumber(
                          value: numericValue!,
                          suffix: valueSuffix,
                          style: textStyle,
                          reduceMotion: reduceMotion,
                        )
                      : Text(valueText, style: textStyle),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
        if (subLabel != null && subLabel!.isNotEmpty)
          Text(
            subLabel!,
            style: TextStyle(fontSize: 10, color: palette.textMuted),
          ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;

  _RingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    if (progress > 0.001) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.activeColor != activeColor;
  }
}
