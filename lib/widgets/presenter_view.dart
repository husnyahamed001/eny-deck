import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'macos_chrome.dart';
import 'motion_kit.dart';

class PresenterRemoteView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const PresenterRemoteView({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<PresenterRemoteView> createState() => _PresenterRemoteViewState();
}

class _PresenterRemoteViewState extends State<PresenterRemoteView>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  int _elapsedSec = 0;
  bool _running = false;
  int _slideCounter = 1;

  // Built-in Hold-for-Laser thumb pad state
  bool _spotlightMode = false;
  Color _laserColor = const Color(0xFFFF3B30);
  Offset? _padPos; // normalized 0..1 while finger is down
  Offset? _pingPos;
  int _lastLaserSendMs = 0;
  int _lastTapUpMs = 0;
  late final AnimationController _pingCtrl;

  static const List<Color> _laserPalette = [
    Color(0xFFFF3B30),
    Color(0xFF0A84FF),
    Color(0xFFFF9F0A),
    Color(0xFF30D158),
  ];

  @override
  void initState() {
    super.initState();
    _pingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pingCtrl.dispose();
    if (_padPos != null) {
      widget.conn.sendOverlayEvent({'action': 'laser_off'});
    }
    super.dispose();
  }

  void _toggleTimer() {
    widget.conn.triggerHaptic();
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
    } else {
      setState(() => _running = true);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsedSec += 1);
      });
    }
  }

  void _send(String action, {int delta = 0}) {
    widget.conn.triggerHaptic(heavy: true);
    widget.conn.presenterAction(action);
    if (action == 'start') {
      setState(() => _slideCounter = 1);
    } else if (delta != 0) {
      setState(() => _slideCounter = (_slideCounter + delta).clamp(1, 999));
    }
  }

  String _colorHex(Color c) {
    final argb = c.toARGB32();
    return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  }

  void _updateLaser(Offset localPos, Size size, {bool force = false}) {
    if (size.width <= 0 || size.height <= 0) return;
    final nx = (localPos.dx / size.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / size.height).clamp(0.0, 1.0);
    setState(() => _padPos = Offset(nx, ny));

    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _lastLaserSendMs < 16) return;
    _lastLaserSendMs = now;
    widget.conn.sendOverlayEvent({
      'action': 'laser_move',
      'x': nx,
      'y': ny,
      'mode': _spotlightMode ? 'spotlight' : 'laser',
      'color': _colorHex(_laserColor),
      'radius': _spotlightMode ? 0.14 : 0.015,
    });
  }

  void _triggerPing(Offset localPos, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final nx = (localPos.dx / size.width).clamp(0.0, 1.0);
    final ny = (localPos.dy / size.height).clamp(0.0, 1.0);
    widget.conn.triggerHaptic(heavy: true);
    widget.conn.sendOverlayEvent({
      'action': 'laser_ping',
      'x': nx,
      'y': ny,
      'color': _colorHex(_laserColor),
    });
    setState(() => _pingPos = Offset(nx, ny));
    if (widget.conn.reduceMotion) {
      _pingCtrl.value = 1.0;
    } else {
      _pingCtrl.forward(from: 0.0);
    }
  }

  void _endLaser() {
    if (_padPos == null) return;
    setState(() => _padPos = null);
    widget.conn.sendOverlayEvent({'action': 'laser_off'});
  }

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final reduceMotion = widget.conn.reduceMotion;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          // Top Presenter Telemetry Bar with OdometerNumber + tabular-nums timer
          GlassCard(
            palette: p,
            child: Row(
              children: [
                Icon(Icons.slideshow_rounded, color: p.accent, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PRESENTATION REMOTE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          OdometerNumber(
                            value: _slideCounter,
                            prefix: 'Slide ',
                            reduceMotion: reduceMotion,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _running ? p.good : p.textMuted.withValues(alpha: 0.45),
                              ),
                            ),
                          ),
                          Text(
                            _fmt(_elapsedSec),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _running ? p.accent : p.textPrimary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _toggleTimer,
                    icon: Icon(_running ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 17),
                    label: Text(_running ? 'Pause' : 'Timer'),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Reset Timer & Slide',
                    onPressed: () {
                      widget.conn.triggerHaptic();
                      _timer?.cancel();
                      setState(() {
                        _running = false;
                        _elapsedSec = 0;
                        _slideCounter = 1;
                      });
                    },
                    icon: Icon(Icons.refresh_rounded, color: p.textMuted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Main Slide Navigation Pads
          Expanded(
            flex: 5,
            child: Row(
              children: [
                Expanded(
                  child: _SlideActionPad(
                    palette: p,
                    icon: Icons.arrow_back_rounded,
                    label: 'PREVIOUS',
                    accent: p.textMuted,
                    reduceMotion: reduceMotion,
                    onTap: () => _send('prev', delta: -1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: _SlideActionPad(
                    palette: p,
                    icon: Icons.arrow_forward_rounded,
                    label: 'NEXT SLIDE',
                    accent: p.accent,
                    reduceMotion: reduceMotion,
                    onTap: () => _send('next', delta: 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Built-in Hold-for-Laser & Spotlight Thumb Pad
          Expanded(
            flex: 4,
            child: GlassCard(
              palette: p,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        _spotlightMode ? Icons.highlight_rounded : Icons.flare_rounded,
                        size: 16,
                        color: _laserColor,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _spotlightMode ? 'SPOTLIGHT PAD' : 'LASER PAD',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Hold & drag to point, double-tap to ping',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ),
                      // Color dots
                      ..._laserPalette.map((c) {
                        final selected = c.toARGB32() == _laserColor.toARGB32();
                        return GestureDetector(
                          onTap: () {
                            widget.conn.triggerHaptic();
                            setState(() => _laserColor = c);
                          },
                          child: Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.only(left: 4),
                            alignment: Alignment.center,
                            child: AnimatedContainer(
                              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
                              width: selected ? 18 : 14,
                              height: selected ? 18 : 14,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? Colors.white : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(width: 8),
                      // Laser vs Spotlight pill toggle
                      Container(
                        height: 32,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: p.subtleBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _modeChip(p, 'Laser', !_spotlightMode, () {
                              widget.conn.triggerHaptic();
                              setState(() => _spotlightMode = false);
                            }),
                            _modeChip(p, 'Spot', _spotlightMode, () {
                              widget.conn.triggerHaptic();
                              setState(() => _spotlightMode = true);
                            }),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final padSize = Size(constraints.maxWidth, constraints.maxHeight);
                        return Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (e) {
                            widget.conn.triggerHaptic();
                            final now = DateTime.now().millisecondsSinceEpoch;
                            if (now - _lastTapUpMs < 280) {
                              _triggerPing(e.localPosition, padSize);
                            }
                            _updateLaser(e.localPosition, padSize, force: true);
                          },
                          onPointerMove: (e) => _updateLaser(e.localPosition, padSize),
                          onPointerUp: (_) {
                            _lastTapUpMs = DateTime.now().millisecondsSinceEpoch;
                            _endLaser();
                          },
                          onPointerCancel: (_) => _endLaser(),
                          child: AnimatedContainer(
                            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: _padPos != null
                                  ? _laserColor.withValues(alpha: 0.10)
                                  : p.subtleBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _padPos != null
                                    ? _laserColor.withValues(alpha: 0.75)
                                    : p.border,
                                width: _padPos != null ? 1.5 : 1.0,
                              ),
                            ),
                            child: CustomPaint(
                              painter: _LaserPadPainter(
                                pos: _padPos,
                                pingPos: _pingPos,
                                pingProgress: _pingCtrl.value,
                                color: _laserColor,
                                spotlight: _spotlightMode,
                                gridColor: p.border.withValues(alpha: 0.45),
                              ),
                              child: Center(
                                child: AnimatedOpacity(
                                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
                                  opacity: _padPos == null ? 0.85 : 0.0,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _spotlightMode ? Icons.highlight_rounded : Icons.flare_rounded,
                                        size: 18,
                                        color: p.textMuted,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _spotlightMode
                                            ? 'Hold anywhere to spotlight laptop screen'
                                            : 'Hold anywhere to beam live laser on laptop',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.textMuted,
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
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Quick Presentation Controls
          GlassCard(
            palette: p,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _ctrlBtn(p, Icons.play_circle_outline_rounded, 'Start (F5)', () => _send('start')),
                _ctrlBtn(p, Icons.play_arrow_outlined, 'From Current', () => _send('start_current')),
                _ctrlBtn(p, Icons.contrast_rounded, 'Black Screen', () => _send('black')),
                _ctrlBtn(p, Icons.light_mode_outlined, 'White Screen', () => _send('white')),
                _ctrlBtn(p, Icons.stop_circle_outlined, 'Exit (Esc)', () => _send('exit')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip(DeckPalette p, String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? p.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : p.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _ctrlBtn(DeckPalette p, IconData icon, String label, VoidCallback onTap) {
    return SizedBox(
      height: 44,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16, color: p.accent),
        label: Text(label, style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _SlideActionPad extends StatefulWidget {
  final DeckPalette palette;
  final IconData icon;
  final String label;
  final Color accent;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _SlideActionPad({
    required this.palette,
    required this.icon,
    required this.label,
    required this.accent,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  State<_SlideActionPad> createState() => _SlideActionPadState();
}

class _SlideActionPadState extends State<_SlideActionPad> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: (_pressed && !widget.reduceMotion) ? 0.96 : 1.0,
        duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
        curve: MotionCurves.snappy,
        child: Container(
          decoration: BoxDecoration(
            color: _pressed ? widget.accent.withValues(alpha: 0.14) : p.surfaceGlass,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: widget.accent.withValues(alpha: _pressed ? 0.85 : 0.45),
              width: 1.4,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, size: 48, color: widget.accent),
              const SizedBox(height: 8),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LaserPadPainter extends CustomPainter {
  final Offset? pos;
  final Offset? pingPos;
  final double pingProgress;
  final Color color;
  final bool spotlight;
  final Color gridColor;

  _LaserPadPainter({
    required this.pos,
    required this.pingPos,
    required this.pingProgress,
    required this.color,
    required this.spotlight,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle 16:9 guide crosshairs
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(size.width * 0.5, 10), Offset(size.width * 0.5, size.height - 10), gridPaint);
    canvas.drawLine(Offset(10, size.height * 0.5), Offset(size.width - 10, size.height * 0.5), gridPaint);

    // Expanding Bullseye ping ring
    if (pingPos != null && pingProgress > 0.0 && pingProgress < 1.0) {
      final c = Offset(pingPos!.dx * size.width, pingPos!.dy * size.height);
      final alpha = (1.0 - pingProgress).clamp(0.0, 1.0);
      final r = 10 + pingProgress * 34;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * alpha
          ..color = color.withValues(alpha: alpha),
      );
    }

    // Active Laser / Spotlight cursor feedback
    if (pos != null) {
      final c = Offset(pos!.dx * size.width, pos!.dy * size.height);
      if (spotlight) {
        canvas.drawCircle(
          c,
          28,
          Paint()
            ..color = color.withValues(alpha: 0.16)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          c,
          28,
          Paint()
            ..color = color.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      } else {
        canvas.drawCircle(
          c,
          14,
          Paint()
            ..color = color.withValues(alpha: 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawCircle(c, 5.5, Paint()..color = color);
        canvas.drawCircle(c, 2.5, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LaserPadPainter old) =>
      old.pos != pos ||
      old.pingPos != pingPos ||
      old.pingProgress != pingProgress ||
      old.color != color ||
      old.spotlight != spotlight;
}
