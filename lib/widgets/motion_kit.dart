import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared spring curves & motion timings for eNY Deck.
class MotionCurves {
  static const Curve spring = Cubic(0.34, 1.56, 0.64, 1.0);
  static const Curve snappy = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve smooth = Curves.easeOutCubic;
}

/// #1 Toggle Squash — elastic thumb stretch/squash switch.
class SquashToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color activeColor;
  final Color inactiveColor;
  final bool reduceMotion;

  const SquashToggle({
    super.key,
    required this.value,
    required this.onChanged,
    required this.activeColor,
    required this.inactiveColor,
    this.reduceMotion = false,
  });

  @override
  State<SquashToggle> createState() => _SquashToggleState();
}

class _SquashToggleState extends State<SquashToggle> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final dur = widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 240);
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onChanged(!widget.value);
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: dur,
        curve: MotionCurves.snappy,
        width: 48,
        height: 28,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: widget.value ? widget.activeColor : widget.inactiveColor,
          borderRadius: BorderRadius.circular(99),
        ),
        child: AnimatedAlign(
          duration: dur,
          curve: MotionCurves.spring,
          alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
          child: AnimatedContainer(
            duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
            curve: MotionCurves.snappy,
            width: _pressed ? 27 : 22,
            height: _pressed ? 20 : 22,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
              boxShadow: const [
                BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// #2 Hold to Delete / Confirm — press-and-hold fill progress preventing accidental destructive taps.
class HoldToConfirmButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onConfirmed;
  final Color fillColor;
  final Duration holdDuration;
  final BorderRadius borderRadius;
  final bool reduceMotion;

  const HoldToConfirmButton({
    super.key,
    required this.child,
    required this.onConfirmed,
    required this.fillColor,
    this.holdDuration = const Duration(milliseconds: 750),
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.reduceMotion = false,
  });

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.holdDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_fired) {
          _fired = true;
          widget.onConfirmed();
          _ctrl.reset();
        }
      });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _startHold() {
    _fired = false;
    if (widget.reduceMotion) {
      widget.onConfirmed();
      return;
    }
    _ctrl.forward(from: 0);
  }

  void _cancelHold() {
    if (!_fired && _ctrl.isAnimating) {
      _ctrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _startHold(),
      onTapUp: (_) => _cancelHold(),
      onTapCancel: _cancelHold,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final scale = 1.0 - (_ctrl.value * 0.04);
          return Transform.scale(
            scale: scale,
            child: ClipRRect(
              borderRadius: widget.borderRadius,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: _ctrl.value,
                      child: Container(color: widget.fillColor.withValues(alpha: 0.28)),
                    ),
                  ),
                  child!,
                ],
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// #5 Skeleton Handoff — animated shimmer smoothly cross-fading into loaded content.
class SkeletonHandoff extends StatefulWidget {
  final bool loading;
  final Widget child;
  final double height;
  final BorderRadius borderRadius;
  final Color baseColor;
  final Color highlightColor;
  final bool reduceMotion;

  const SkeletonHandoff({
    super.key,
    required this.loading,
    required this.child,
    this.height = 68,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.baseColor = const Color(0x18FFFFFF),
    this.highlightColor = const Color(0x36FFFFFF),
    this.reduceMotion = false,
  });

  @override
  State<SkeletonHandoff> createState() => _SkeletonHandoffState();
}

class _SkeletonHandoffState extends State<SkeletonHandoff> with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
    if (widget.loading && !widget.reduceMotion) _shimmer.repeat();
  }

  @override
  void didUpdateWidget(covariant SkeletonHandoff oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading && !widget.reduceMotion) {
      if (!_shimmer.isAnimating) _shimmer.repeat();
    } else if (_shimmer.isAnimating) {
      _shimmer.stop();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
      switchInCurve: MotionCurves.smooth,
      child: widget.loading
          ? AnimatedBuilder(
              key: const ValueKey('skeleton'),
              animation: _shimmer,
              builder: (context, _) {
                final x = (_shimmer.value * 2.4) - 1.2;
                return Container(
                  height: widget.height,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.8, 0),
                      end: Alignment(x + 0.8, 0),
                      colors: [widget.baseColor, widget.highlightColor, widget.baseColor],
                    ),
                  ),
                );
              },
            )
          : KeyedSubtree(key: const ValueKey('content'), child: widget.child),
    );
  }
}

/// #6 Button to Progress + #18 Checkmark Draw — morphing action button (idle -> loading -> done).
enum ActionButtonPhase { idle, loading, success }

class ProgressActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final ActionButtonPhase phase;
  final VoidCallback? onPressed;
  final Color accent;
  final Color foreground;
  final bool reduceMotion;

  const ProgressActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.phase,
    required this.onPressed,
    required this.accent,
    this.foreground = Colors.black,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
      curve: MotionCurves.snappy,
      height: 40,
      decoration: BoxDecoration(
        color: phase == ActionButtonPhase.success ? const Color(0xFF22C55E) : accent,
        borderRadius: BorderRadius.circular(phase == ActionButtonPhase.loading ? 99 : 12),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: phase == ActionButtonPhase.idle ? onPressed : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: AnimatedSwitcher(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
              child: phase == ActionButtonPhase.loading
                  ? SizedBox(
                      key: const ValueKey('spin'),
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: foreground),
                    )
                  : phase == ActionButtonPhase.success
                      ? CheckmarkDrawBadge(
                          key: const ValueKey('done'),
                          size: 20,
                          color: Colors.white,
                          reduceMotion: reduceMotion,
                        )
                      : Row(
                          key: const ValueKey('idle'),
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 16, color: foreground),
                            const SizedBox(width: 6),
                            Text(
                              label,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: foreground),
                            ),
                          ],
                        ),
            ),
          ),
        ),
      ),
    );
  }
}

/// #7 Search Unroll — compact icon smoothly unrolling into an inline search box.
class UnrollingSearchBar extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final String hintText;
  final Color accent;
  final Color surfaceColor;
  final Color borderColor;
  final Color textColor;
  final Color mutedColor;
  final bool reduceMotion;

  const UnrollingSearchBar({
    super.key,
    required this.onChanged,
    this.hintText = 'Filter...',
    required this.accent,
    required this.surfaceColor,
    required this.borderColor,
    required this.textColor,
    required this.mutedColor,
    this.reduceMotion = false,
  });

  @override
  State<UnrollingSearchBar> createState() => _UnrollingSearchBarState();
}

class _UnrollingSearchBarState extends State<UnrollingSearchBar> {
  bool _open = false;
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _open = !_open;
      if (!_open) {
        _ctrl.clear();
        widget.onChanged('');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
      curve: MotionCurves.snappy,
      width: _open ? 190 : 34,
      height: 34,
      decoration: BoxDecoration(
        color: widget.surfaceColor,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _open ? widget.accent : widget.borderColor),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: _toggle,
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              width: 32,
              height: 32,
              child: Icon(_open ? Icons.close_rounded : Icons.search_rounded, size: 16, color: _open ? widget.accent : widget.mutedColor),
            ),
          ),
          if (_open)
            Expanded(
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                onChanged: widget.onChanged,
                style: TextStyle(fontSize: 12, color: widget.textColor),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.only(right: 10, bottom: 2),
                  hintText: widget.hintText,
                  hintStyle: TextStyle(fontSize: 11.5, color: widget.mutedColor),
                  border: InputBorder.none,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// #10 Liquid Heart / Pin Burst — fluid ring + bounce pop for favorites, pins, and ambience.
class LiquidBurstButton extends StatefulWidget {
  final bool active;
  final IconData activeIcon;
  final IconData inactiveIcon;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;
  final double size;
  final bool reduceMotion;

  const LiquidBurstButton({
    super.key,
    required this.active,
    required this.activeIcon,
    required this.inactiveIcon,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
    this.size = 18,
    this.reduceMotion = false,
  });

  @override
  State<LiquidBurstButton> createState() => _LiquidBurstButtonState();
}

class _LiquidBurstButtonState extends State<LiquidBurstButton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void didUpdateWidget(covariant LiquidBurstButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active && !widget.reduceMotion) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final v = _ctrl.value;
          final bounce = v == 0 || v == 1
              ? 1.0
              : 1.0 + math.sin(v * math.pi) * 0.28;
          return SizedBox(
            width: widget.size + 14,
            height: widget.size + 14,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (v > 0 && v < 1)
                  Container(
                    width: (widget.size + 12) * (0.5 + v * 0.7),
                    height: (widget.size + 12) * (0.5 + v * 0.7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.activeColor.withValues(alpha: (1 - v) * 0.7),
                        width: 2.0 * (1 - v),
                      ),
                    ),
                  ),
                Transform.scale(
                  scale: bounce,
                  child: Icon(
                    widget.active ? widget.activeIcon : widget.inactiveIcon,
                    size: widget.size,
                    color: widget.active ? widget.activeColor : widget.inactiveColor,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// #12 Number Odometer — smooth rolling digit counter for live CPU/RAM/Battery/Volume/FPS.
class OdometerNumber extends StatelessWidget {
  final num value;
  final String suffix;
  final String prefix;
  final TextStyle? style;
  final bool reduceMotion;

  const OdometerNumber({
    super.key,
    required this.value,
    this.suffix = '',
    this.prefix = '',
    this.style,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) {
      return Text('$prefix${value.round()}$suffix', style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: const Duration(milliseconds: 320),
      curve: MotionCurves.snappy,
      builder: (context, val, _) => Text(
        '$prefix${val.round()}$suffix',
        style: style,
      ),
    );
  }
}

/// #13 Text Decode — crisp character scramble reveal when track title or window name changes.
class DecodeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final int maxLines;
  final bool reduceMotion;

  const DecodeText({
    super.key,
    required this.text,
    this.style,
    this.maxLines = 1,
    this.reduceMotion = false,
  });

  @override
  State<DecodeText> createState() => _DecodeTextState();
}

class _DecodeTextState extends State<DecodeText> {
  static const _glyphs = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#%*+';
  Timer? _timer;
  String _shown = '';
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    _shown = widget.text;
  }

  @override
  void didUpdateWidget(covariant DecodeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _startDecode();
    }
  }

  void _startDecode() {
    _timer?.cancel();
    if (widget.reduceMotion || widget.text.isEmpty) {
      setState(() => _shown = widget.text);
      return;
    }
    _frame = 0;
    final target = widget.text;
    final rng = math.Random();
    _timer = Timer.periodic(const Duration(milliseconds: 24), (t) {
      _frame++;
      final settled = (_frame * 1.4).floor();
      if (settled >= target.length) {
        t.cancel();
        if (mounted) setState(() => _shown = target);
        return;
      }
      final buf = StringBuffer();
      for (var i = 0; i < target.length; i++) {
        if (i < settled || target[i] == ' ') {
          buf.write(target[i]);
        } else {
          buf.write(_glyphs[rng.nextInt(_glyphs.length)]);
        }
      }
      if (mounted) setState(() => _shown = buf.toString());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _shown,
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
  }
}

/// #18 Checkmark Draw — animated circle + tick stroke draw.
class CheckmarkDrawBadge extends StatefulWidget {
  final double size;
  final Color color;
  final bool reduceMotion;

  const CheckmarkDrawBadge({
    super.key,
    this.size = 24,
    this.color = const Color(0xFF22C55E),
    this.reduceMotion = false,
  });

  @override
  State<CheckmarkDrawBadge> createState() => _CheckmarkDrawBadgeState();
}

class _CheckmarkDrawBadgeState extends State<CheckmarkDrawBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 420),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => CustomPaint(
        size: Size.square(widget.size),
        painter: _CheckDrawPainter(progress: _ctrl.value, color: widget.color),
      ),
    );
  }
}

class _CheckDrawPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _CheckDrawPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.1).clamp(1.8, 3.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final circleT = (progress / 0.55).clamp(0.0, 1.0);
    final rect = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * circleT, false, p);

    if (progress > 0.45) {
      final tickT = ((progress - 0.45) / 0.55).clamp(0.0, 1.0);
      final p0 = Offset(size.width * 0.28, size.height * 0.52);
      final p1 = Offset(size.width * 0.44, size.height * 0.68);
      final p2 = Offset(size.width * 0.74, size.height * 0.34);
      final path = Path()..moveTo(p0.dx, p0.dy);
      if (tickT < 0.45) {
        final t = tickT / 0.45;
        path.lineTo(p0.dx + (p1.dx - p0.dx) * t, p0.dy + (p1.dy - p0.dy) * t);
      } else {
        final t = (tickT - 0.45) / 0.55;
        path.lineTo(p1.dx, p1.dy);
        path.lineTo(p1.dx + (p2.dx - p1.dx) * t, p1.dy + (p2.dy - p1.dy) * t);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckDrawPainter oldDelegate) => oldDelegate.progress != progress;
}

/// #21 Magnetic Spring Press — tactile spring scale-down on press for tiles and buttons.
class MagneticPress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final bool reduceMotion;

  const MagneticPress({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.reduceMotion = false,
  });

  @override
  State<MagneticPress> createState() => _MagneticPressState();
}

class _MagneticPressState extends State<MagneticPress> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      onDoubleTap: widget.onDoubleTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: (_down && !widget.reduceMotion) ? 0.94 : 1.0,
        duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
        curve: MotionCurves.spring,
        child: widget.child,
      ),
    );
  }
}

/// #22 Liquid Slider Pill — expanding macOS Control Center-style pill slider.
class LiquidSliderPill extends StatefulWidget {
  final double value; // 0..100
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color accent;
  final Color trackColor;
  final Color borderColor;
  final bool reduceMotion;

  const LiquidSliderPill({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    required this.accent,
    required this.trackColor,
    required this.borderColor,
    this.reduceMotion = false,
  });

  @override
  State<LiquidSliderPill> createState() => _LiquidSliderPillState();
}

class _LiquidSliderPillState extends State<LiquidSliderPill> {
  bool _dragging = false;

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    final pct = ((dx / width) * 100.0).clamp(0.0, 100.0);
    widget.onChanged(pct);
  }

  @override
  Widget build(BuildContext context) {
    final norm = (widget.value / 100.0).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, box) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            setState(() => _dragging = true);
            _updateFromDx(d.localPosition.dx, box.maxWidth);
          },
          onHorizontalDragUpdate: (d) => _updateFromDx(d.localPosition.dx, box.maxWidth),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onChangeEnd?.call(widget.value);
          },
          onTapUp: (d) {
            final pct = ((d.localPosition.dx / math.max(1, box.maxWidth)) * 100.0).clamp(0.0, 100.0);
            widget.onChanged(pct);
            widget.onChangeEnd?.call(pct);
          },
          child: SizedBox(
            height: 28,
            child: Center(
              child: AnimatedContainer(
                duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
                curve: MotionCurves.spring,
                height: (_dragging && !widget.reduceMotion) ? 18 : 12,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: widget.trackColor,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: _dragging ? widget.accent : widget.borderColor),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: norm,
                      child: Container(
                        decoration: BoxDecoration(
                          color: widget.accent,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// #24 Pulse Beacon Ripple — concentric radar ripple rings for live status / LAN scan / Ping.
class PulseBeacon extends StatefulWidget {
  final Color color;
  final double size;
  final bool active;
  final bool reduceMotion;

  const PulseBeacon({
    super.key,
    required this.color,
    this.size = 10,
    this.active = true,
    this.reduceMotion = false,
  });

  @override
  State<PulseBeacon> createState() => _PulseBeaconState();
}

class _PulseBeaconState extends State<PulseBeacon> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    if (widget.active && !widget.reduceMotion) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant PulseBeacon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !widget.reduceMotion) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size * 2.2,
      height: widget.size * 2.2,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final v = _ctrl.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active && !widget.reduceMotion)
                Container(
                  width: widget.size * (1.0 + v * 1.2),
                  height: widget.size * (1.0 + v * 1.2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: (1 - v) * 0.42),
                  ),
                ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// #25 Live Audio EQ Bars — compact physics-damped equalizer bars for media & audio cards.
class LiveEqBars extends StatefulWidget {
  final bool active;
  final Color color;
  final int barCount;
  final double height;
  final bool reduceMotion;

  const LiveEqBars({
    super.key,
    required this.active,
    required this.color,
    this.barCount = 4,
    this.height = 16,
    this.reduceMotion = false,
  });

  @override
  State<LiveEqBars> createState() => _LiveEqBarsState();
}

class _LiveEqBarsState extends State<LiveEqBars> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    if (widget.active && !widget.reduceMotion) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant LiveEqBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !widget.reduceMotion) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else if (_ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final phase = _ctrl.value * math.pi * 2;
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(widget.barCount, (i) {
              final norm = (widget.active && !widget.reduceMotion)
                  ? (0.28 + 0.72 * ((math.sin(phase + i * 1.35) + 1) / 2))
                  : 0.25;
              return Container(
                width: 3,
                height: (widget.height * norm).clamp(3.0, widget.height),
                margin: const EdgeInsets.symmetric(horizontal: 1.2),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// #26 Staggered Cascade Entry — crisp staggered slide + fade reveal.
class CascadeReveal extends StatefulWidget {
  final Widget child;
  final int index;
  final bool reduceMotion;

  const CascadeReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.reduceMotion = false,
  });

  @override
  State<CascadeReveal> createState() => _CascadeRevealState();
}

class _CascadeRevealState extends State<CascadeReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
    );
    if (widget.reduceMotion) {
      _ctrl.value = 1.0;
    } else {
      final ms = (widget.index.clamp(0, 8) * 35);
      _delay = Timer(Duration(milliseconds: ms), () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = MotionCurves.smooth.transform(_ctrl.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 10),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// #16 Toast Stack — layered spring-stacked floating toasts replacing flat SnackBars.
class MotionToastItem {
  final String id;
  final String message;
  final IconData icon;
  final Color? accent;

  const MotionToastItem({
    required this.id,
    required this.message,
    this.icon = Icons.check_circle_outline_rounded,
    this.accent,
  });
}

class MotionToastController extends ChangeNotifier {
  final List<MotionToastItem> _items = [];
  List<MotionToastItem> get items => List.unmodifiable(_items);

  void show(String message, {IconData icon = Icons.check_circle_outline_rounded, Color? accent, Duration duration = const Duration(milliseconds: 2200)}) {
    final id = 't-${DateTime.now().microsecondsSinceEpoch}';
    _items.insert(0, MotionToastItem(id: id, message: message, icon: icon, accent: accent));
    if (_items.length > 3) _items.removeLast();
    notifyListeners();
    Future.delayed(duration, () {
      _items.removeWhere((e) => e.id == id);
      notifyListeners();
    });
  }
}

class MotionToastStack extends StatelessWidget {
  final MotionToastController controller;
  final Color surfaceColor;
  final Color borderColor;
  final Color textColor;
  final Color defaultAccent;
  final bool reduceMotion;

  const MotionToastStack({
    super.key,
    required this.controller,
    required this.surfaceColor,
    required this.borderColor,
    required this.textColor,
    required this.defaultAccent,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final items = controller.items;
        if (items.isEmpty) return const SizedBox.shrink();
        return IgnorePointer(
          child: SizedBox(
            height: 76,
            width: 300,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: List.generate(items.length, (revIdx) {
                final idx = items.length - 1 - revIdx;
                final item = items[idx];
                final scale = 1.0 - (idx * 0.06);
                final dy = -(idx * 10.0);
                final opacity = (1.0 - idx * 0.25).clamp(0.3, 1.0);
                return AnimatedPositioned(
                  key: ValueKey(item.id),
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
                  curve: MotionCurves.spring,
                  bottom: 8 - dy,
                  child: AnimatedOpacity(
                    duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
                    opacity: opacity,
                    child: Transform.scale(
                      scale: scale,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 290),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: (item.accent ?? defaultAccent).withValues(alpha: 0.5)),
                          boxShadow: const [
                            BoxShadow(color: Color(0x44000000), blurRadius: 16, offset: Offset(0, 6)),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(item.icon, size: 16, color: item.accent ?? defaultAccent),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                item.message,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}

/// #11 Dark Mode / Theme Radial Wipe — circular expanding reveal from tap origin on theme change.
class ThemeWipeOverlay extends StatefulWidget {
  final Object themeKey;
  final Offset? origin;
  final Color flashColor;
  final bool reduceMotion;
  final Widget child;

  const ThemeWipeOverlay({
    super.key,
    required this.themeKey,
    required this.flashColor,
    required this.child,
    this.origin,
    this.reduceMotion = false,
  });

  @override
  State<ThemeWipeOverlay> createState() => _ThemeWipeOverlayState();
}

class _ThemeWipeOverlayState extends State<ThemeWipeOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  }

  @override
  void didUpdateWidget(covariant ThemeWipeOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeKey != widget.themeKey && !widget.reduceMotion) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!widget.reduceMotion)
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              if (!_ctrl.isAnimating) return const SizedBox.shrink();
              final t = MotionCurves.snappy.transform(_ctrl.value);
              return IgnorePointer(
                child: CustomPaint(
                  painter: _RadialWipePainter(
                    progress: t,
                    origin: widget.origin,
                    color: widget.flashColor,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _RadialWipePainter extends CustomPainter {
  final double progress;
  final Offset? origin;
  final Color color;

  _RadialWipePainter({required this.progress, required this.origin, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = origin ?? Offset(size.width * 0.88, 28);
    final maxR = math.sqrt(size.width * size.width + size.height * size.height);
    final r = maxR * progress;
    final alpha = ((1.0 - progress) * 0.28).clamp(0.0, 0.28);
    final fillPaint = Paint()..color = color.withValues(alpha: alpha);
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color.withValues(alpha: ((1.0 - progress) * 0.65).clamp(0.0, 0.65));
    canvas.drawCircle(center, r, fillPaint);
    canvas.drawCircle(center, r, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _RadialWipePainter old) =>
      old.progress != progress || old.origin != origin || old.color != color;
}

/// #15 Avatar Fan-Out — overlapping device/host badges that fan out smoothly on tap.
class AvatarFanOutItem {
  final IconData icon;
  final Color color;
  final String tooltip;

  const AvatarFanOutItem({required this.icon, required this.color, required this.tooltip});
}

class AvatarFanOutStack extends StatefulWidget {
  final List<AvatarFanOutItem> items;
  final bool reduceMotion;
  final VoidCallback? onTapExpanded;

  const AvatarFanOutStack({
    super.key,
    required this.items,
    this.reduceMotion = false,
    this.onTapExpanded,
  });

  @override
  State<AvatarFanOutStack> createState() => _AvatarFanOutStackState();
}

class _AvatarFanOutStackState extends State<AvatarFanOutStack> {
  bool _fanned = false;

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final visible = widget.items.take(4).toList();
    const double size = 24;
    final double step = _fanned ? 27 : 14;
    final double width = size + (visible.length - 1) * step;
    final dur = widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 280);

    return GestureDetector(
      onTap: () {
        setState(() => _fanned = !_fanned);
        if (_fanned && widget.onTapExpanded != null) {
          widget.onTapExpanded!();
        }
      },
      child: AnimatedContainer(
        duration: dur,
        curve: MotionCurves.spring,
        width: width,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: List.generate(visible.length, (i) {
            final item = visible[i];
            return AnimatedPositioned(
              duration: dur,
              curve: MotionCurves.spring,
              left: i * step,
              top: 0,
              child: Tooltip(
                message: item.tooltip,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: item.color.withValues(alpha: 0.22),
                    shape: BoxShape.circle,
                    border: Border.all(color: item.color.withValues(alpha: 0.85), width: 1.4),
                    boxShadow: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1)),
                    ],
                  ),
                  child: Icon(item.icon, size: 12, color: item.color),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// #4 Menu from the Button — anchored spring-scaling popover menu emerging from its trigger.
class SpringPopoverAction {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  const SpringPopoverAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
}

class SpringPopoverMenuButton extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color surfaceColor;
  final Color borderColor;
  final Color textColor;
  final String tooltip;
  final bool reduceMotion;
  final List<SpringPopoverAction> actions;

  const SpringPopoverMenuButton({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.surfaceColor,
    required this.borderColor,
    required this.textColor,
    required this.tooltip,
    required this.actions,
    this.reduceMotion = false,
  });

  void _openMenu(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset.zero);
    final size = box.size;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Quick Actions',
      barrierColor: Colors.transparent,
      transitionDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim, _, __) {
        final curved = reduceMotion ? 1.0 : MotionCurves.spring.transform(anim.value);
        final opacity = anim.value.clamp(0.0, 1.0);
        return Stack(
          children: [
            Positioned(
              top: pos.dy + size.height + 6,
              right: (MediaQuery.of(ctx).size.width - (pos.dx + size.width)).clamp(12.0, 400.0),
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: 0.84 + 0.16 * curved,
                  alignment: Alignment.topRight,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      width: 210,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                        boxShadow: const [
                          BoxShadow(color: Color(0x55000000), blurRadius: 20, offset: Offset(0, 8)),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: actions.map((a) {
                          return InkWell(
                            onTap: () {
                              Navigator.of(ctx).pop();
                              a.onTap();
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              child: Row(
                                children: [
                                  Icon(a.icon, size: 16, color: a.color ?? iconColor),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      a.label,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textColor),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: () => _openMenu(context),
      icon: Icon(icon, size: 18, color: iconColor),
    );
  }
}

/// #23 Island Morph & Breathe — ambient breathing glow and spring size morphing pill.
class BreathingIslandPill extends StatefulWidget {
  final Widget child;
  final Color glowColor;
  final Color backgroundColor;
  final Color borderColor;
  final bool active;
  final bool reduceMotion;
  final VoidCallback? onTap;

  const BreathingIslandPill({
    super.key,
    required this.child,
    required this.glowColor,
    required this.backgroundColor,
    required this.borderColor,
    this.active = false,
    this.reduceMotion = false,
    this.onTap,
  });

  @override
  State<BreathingIslandPill> createState() => _BreathingIslandPillState();
}

class _BreathingIslandPillState extends State<BreathingIslandPill> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
    if (widget.active && !widget.reduceMotion) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant BreathingIslandPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !widget.reduceMotion) {
      if (!_ctrl.isAnimating) _ctrl.repeat(reverse: true);
    } else {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final glow = widget.active && !widget.reduceMotion ? (0.14 + 0.16 * _ctrl.value) : 0.0;
        return InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(99),
          child: AnimatedSize(
            duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
            curve: MotionCurves.spring,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: widget.backgroundColor,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: widget.active ? widget.glowColor.withValues(alpha: 0.45) : widget.borderColor,
                ),
                boxShadow: glow > 0
                    ? [BoxShadow(color: widget.glowColor.withValues(alpha: glow), blurRadius: 12, spreadRadius: 0.5)]
                    : const [],
              ),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}
