import 'dart:math' as math;
import 'dart:ui' show FontFeature, PathMetrics;

import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'motion_kit.dart';

/// Pure-Flutter animated launch screen inspired by Option B (Liquid Glass Island + Comet Dial).
/// Wraps [child] inside a zero-route Stack so the app mounts underneath with zero flicker.
class DeckSplashOverlay extends StatefulWidget {
  final DeckConnectionService conn;
  final Widget child;

  const DeckSplashOverlay({
    super.key,
    required this.conn,
    required this.child,
  });

  @override
  State<DeckSplashOverlay> createState() => _DeckSplashOverlayState();
}

class _DeckSplashOverlayState extends State<DeckSplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _drawProgress;
  late final Animation<double> _cometSpin;
  late final Animation<double> _textOpacity;
  late final Animation<double> _exitFade;
  late final Animation<double> _exitScale;
  bool _done = false;
  bool _showTitle = false;

  @override
  void initState() {
    super.initState();
    final reduced = widget.conn.reduceMotion;
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: reduced ? 360 : 1650),
    );

    _drawProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.0, 0.50, curve: Curves.easeOutCubic),
      ),
    );

    _cometSpin = Tween<double>(begin: 0.0, end: 1.25).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.25, 0.88, curve: Curves.easeInOutCubic),
      ),
    );

    _textOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.42, 0.65, curve: Curves.easeOut),
      ),
    );

    _exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.80, 1.0, curve: Curves.easeInOut),
      ),
    );

    _exitScale = Tween<double>(begin: 1.0, end: reduced ? 1.0 : 1.045).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.80, 1.0, curve: Curves.easeInCubic),
      ),
    );

    _ctrl.addListener(() {
      if (!_showTitle && _ctrl.value >= 0.40) {
        if (mounted) setState(() => _showTitle = true);
      }
    });

    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });

    if (reduced) {
      _showTitle = true;
    }
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _statusLabel() {
    final host = widget.conn.activeHost;
    if (widget.conn.connState == DeckConnState.connected) {
      return 'Connected to ${host?.name ?? 'Laptop'}';
    }
    if (host != null && widget.conn.connState == DeckConnState.connecting) {
      return 'Connecting to ${host.name}...';
    }
    return 'Ready to pair';
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    final palette = DeckPalette.of(widget.conn.themeId);
    final reduced = widget.conn.reduceMotion;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            return IgnorePointer(
              ignoring: _exitFade.value < 0.15,
              child: Opacity(
                opacity: _exitFade.value.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: _exitScale.value,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0xFF080D18),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 144,
                            height: 144,
                            child: CustomPaint(
                              painter: _IslandDialEmblemPainter(
                                drawProgress: reduced ? 1.0 : _drawProgress.value,
                                cometPhase: reduced ? 0.35 : _cometSpin.value,
                                accent: palette.accent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Opacity(
                            opacity: reduced ? 1.0 : _textOpacity.value,
                            child: Column(
                              children: [
                                if (_showTitle)
                                  DecodeText(
                                    text: 'eNY DECK',
                                    reduceMotion: reduced,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 3.4,
                                      color: Color(0xFFF8FAFC),
                                      decoration: TextDecoration.none,
                                    ),
                                  )
                                else
                                  const SizedBox(height: 27),
                                const SizedBox(height: 8),
                                AnimatedBuilder(
                                  animation: widget.conn,
                                  builder: (context, _) => Text(
                                    _statusLabel(),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.4,
                                      color: const Color(0xFF94A3B8),
                                      decoration: TextDecoration.none,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _IslandDialEmblemPainter extends CustomPainter {
  final double drawProgress;
  final double cometPhase;
  final Color accent;

  _IslandDialEmblemPainter({
    required this.drawProgress,
    required this.cometPhase,
    required this.accent,
  });

  void _drawPartialPath(Canvas canvas, Path path, double fraction, Paint paint) {
    if (fraction <= 0) return;
    if (fraction >= 1) {
      canvas.drawPath(path, paint);
      return;
    }
    final PathMetrics metrics = path.computeMetrics();
    for (final metric in metrics) {
      final len = metric.length * fraction;
      if (len > 0) {
        canvas.drawPath(metric.extractPath(0, len), paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final islandRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, size.height * 0.22), width: size.width * 0.62, height: size.height * 0.19),
      Radius.circular(size.height * 0.095),
    );
    final dialCenter = Offset(cx, size.height * 0.62);
    final outerR = size.width * 0.31;
    final innerR = size.width * 0.21;

    // 1. Floating Dynamic Island capsule outline + subtle glass fill
    final islandPath = Path()..addRRect(islandRect);
    final islandFrac = (drawProgress / 0.45).clamp(0.0, 1.0);
    if (islandFrac > 0.2) {
      canvas.drawRRect(
        islandRect,
        Paint()..color = const Color(0xFF0E1726).withValues(alpha: 0.9 * islandFrac),
      );
    }
    _drawPartialPath(
      canvas,
      islandPath,
      islandFrac,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.72),
    );

    // 2. Precision Rotary Dial rings
    final dialFrac = ((drawProgress - 0.20) / 0.60).clamp(0.0, 1.0);
    if (dialFrac > 0) {
      final outerRing = Path()..addOval(Rect.fromCircle(center: dialCenter, radius: outerR));
      final innerRing = Path()..addOval(Rect.fromCircle(center: dialCenter, radius: innerR));

      _drawPartialPath(
        canvas,
        outerRing,
        dialFrac,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = const Color(0xFF94A3B8).withValues(alpha: 0.45),
      );
      _drawPartialPath(
        canvas,
        innerRing,
        dialFrac,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xFFCBD5E1).withValues(alpha: 0.35),
      );

      // Subtle precision tick marks around the dial
      final tickAlpha = ((drawProgress - 0.50) / 0.40).clamp(0.0, 1.0);
      if (tickAlpha > 0) {
        final tickPaint = Paint()
          ..color = const Color(0xFF94A3B8).withValues(alpha: 0.45 * tickAlpha)
          ..strokeWidth = 1.1
          ..strokeCap = StrokeCap.round;
        const int tickCount = 24;
        for (int i = 0; i < tickCount; i++) {
          final a = (i / tickCount) * math.pi * 2;
          final r0 = innerR + 3.0;
          final r1 = innerR + (i % 6 == 0 ? 8.0 : 5.0);
          canvas.drawLine(
            Offset(dialCenter.dx + math.cos(a) * r0, dialCenter.dy + math.sin(a) * r0),
            Offset(dialCenter.dx + math.cos(a) * r1, dialCenter.dy + math.sin(a) * r1),
            tickPaint,
          );
        }
      }
    }

    // 3. #1 Comet Ring glowing accent arc on the dial
    final cometAlpha = ((drawProgress - 0.35) / 0.40).clamp(0.0, 1.0);
    if (cometAlpha > 0) {
      final midR = (outerR + innerR) * 0.5 + 1.5;
      final startAngle = -math.pi * 0.38 + cometPhase * math.pi * 2;
      const sweep = math.pi * 0.62;
      final arcRect = Rect.fromCircle(center: dialCenter, radius: midR);

      // Fading comet trail
      for (int i = 0; i < 6; i++) {
        final t = i / 6.0;
        canvas.drawArc(
          arcRect,
          startAngle + sweep * t * 0.7,
          sweep * 0.32,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2 + t * 1.4
            ..strokeCap = StrokeCap.round
            ..color = accent.withValues(alpha: (0.14 + t * 0.65) * cometAlpha),
        );
      }

      // Glowing comet head
      final headAngle = startAngle + sweep;
      final headPos = Offset(
        dialCenter.dx + math.cos(headAngle) * midR,
        dialCenter.dy + math.sin(headAngle) * midR,
      );
      canvas.drawCircle(
        headPos,
        7.5,
        Paint()
          ..color = accent.withValues(alpha: 0.45 * cometAlpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
      canvas.drawCircle(headPos, 3.0, Paint()..color = Colors.white.withValues(alpha: cometAlpha));
    }
  }

  @override
  bool shouldRepaint(covariant _IslandDialEmblemPainter old) =>
      old.drawProgress != drawProgress ||
      old.cometPhase != cometPhase ||
      old.accent != accent;
}
