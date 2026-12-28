import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';

/// OLED-safe Fullscreen StandBy Clock with gentle pixel-shift burn-in protection (D5).
class StandByClockScreen extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const StandByClockScreen({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<StandByClockScreen> createState() => _StandByClockScreenState();
}

class _StandByClockScreenState extends State<StandByClockScreen> {
  late Timer _clockTimer;
  DateTime _now = DateTime.now();
  int _shiftStep = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      WakelockPlus.enable();
    } catch (_) {}
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        if (_now.second == 0) _shiftStep = (_shiftStep + 1) % 4;
      });
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    if (!widget.conn.fullscreenMode) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    if (!widget.conn.fullscreenMode && !widget.conn.keepScreenAwake) {
      try {
        WakelockPlus.disable();
      } catch (_) {}
    }
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    const offsets = [
      Offset(-4, -3),
      Offset(4, -3),
      Offset(4, 3),
      Offset(-4, 3),
    ];
    final shift = offsets[_shiftStep];
    const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).pop(),
        child: AnimatedBuilder(
          animation: widget.conn,
          builder: (context, _) {
            final snap = widget.conn.snapshot;
            final hr = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
            final ampm = _now.hour >= 12 ? 'PM' : 'AM';
            final dateStr = '${weekdays[_now.weekday - 1]} ${months[_now.month - 1]} ${_now.day}';

            return Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeInOut,
                transform: Matrix4.translationValues(shift.dx, shift.dy, 0),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dateStr,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3.2,
                        color: widget.palette.accent.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${_two(hr)}:${_two(_now.minute)}',
                          style: const TextStyle(
                            fontSize: 112,
                            fontWeight: FontWeight.w200,
                            letterSpacing: -3,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          ampm,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.48),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        _pill('CPU ${snap.cpuPct.round()}%'),
                        _pill('RAM ${snap.ramPct.round()}%'),
                        _pill('Laptop ${snap.batteryPct}%'),
                      ],
                    ),
                    if (snap.mediaTitle.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.music_note_rounded, size: 16, color: widget.palette.accent),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Text(
                              '${snap.mediaTitle}${snap.mediaArtist.isNotEmpty ? ' · ${snap.mediaArtist}' : ''}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, color: Colors.white.withValues(alpha: 0.72)),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 28),
                    Text(
                      'Tap anywhere to exit StandBy',
                      style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.28)),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _pill(String txt) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Text(
        txt,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white.withValues(alpha: 0.72),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
