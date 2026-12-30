import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';

/// Distraction-free Presenter Clicker sheet with talk timer and oversized slide controls.
class PresenterSheet extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const PresenterSheet({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<PresenterSheet> createState() => _PresenterSheetState();
}

class _PresenterSheetState extends State<PresenterSheet> {
  Timer? _timer;
  int _elapsedSec = 0;
  bool _running = false;
  bool _blackout = false;

  @override
  void dispose() {
    _timer?.cancel();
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
        if (mounted) setState(() => _elapsedSec++);
      });
    }
  }

  void _resetTimer() {
    widget.conn.triggerHaptic();
    _timer?.cancel();
    setState(() {
      _running = false;
      _elapsedSec = 0;
    });
  }

  String _formatClock(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _send(String action, {bool heavy = false}) {
    widget.conn.triggerHaptic(heavy: heavy);
    widget.conn.presenterAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceSolid,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: p.border),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.textMuted.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.slideshow_rounded, size: 18, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    'PRESENTER CLICKER',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: p.textPrimary),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: p.cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _running ? p.accent : p.border),
                    ),
                    child: Text(
                      _formatClock(_elapsedSec),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: _running ? p.accent : p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: _running ? 'Pause timer' : 'Start timer',
                    onPressed: _toggleTimer,
                    icon: Icon(_running ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 20, color: p.accent),
                  ),
                  IconButton(
                    tooltip: 'Reset timer',
                    onPressed: _resetTimer,
                    icon: Icon(Icons.replay_rounded, size: 18, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Oversized Prev / Next Slide Controls
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 112,
                      child: OutlinedButton(
                        onPressed: () => _send('prev'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: p.cardBg,
                          side: BorderSide(color: p.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.arrow_back_rounded, size: 30, color: p.textPrimary),
                            const SizedBox(height: 6),
                            Text('PREV', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.textMuted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: SizedBox(
                      height: 112,
                      child: FilledButton(
                        onPressed: () => _send('next', heavy: true),
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.arrow_forward_rounded, size: 36),
                            SizedBox(height: 6),
                            Text('NEXT SLIDE', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Slideshow Actions Row
              Row(
                children: [
                  _cmdBtn(p, Icons.play_circle_outline_rounded, 'Start (F5)', () => _send('start')),
                  const SizedBox(width: 8),
                  _cmdBtn(p, Icons.present_to_all_rounded, 'Current', () => _send('start_current')),
                  const SizedBox(width: 8),
                  _cmdBtn(
                    p,
                    Icons.contrast_rounded,
                    _blackout ? 'Unblack' : 'Black (B)',
                    () {
                      setState(() => _blackout = !_blackout);
                      _send('black');
                    },
                    active: _blackout,
                  ),
                  const SizedBox(width: 8),
                  _cmdBtn(p, Icons.stop_circle_outlined, 'Exit (Esc)', () => _send('exit'), danger: true),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cmdBtn(
    DeckPalette p,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool active = false,
    bool danger = false,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? p.accent.withOpacity(0.18) : p.cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? p.accent : (danger ? p.danger.withOpacity(0.45) : p.border)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 17, color: danger ? p.danger : (active ? p.accent : p.textPrimary)),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: danger ? p.danger : p.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
