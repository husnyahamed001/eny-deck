import 'dart:async';

import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'macos_chrome.dart';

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

class _PresenterRemoteViewState extends State<PresenterRemoteView> {
  Timer? _timer;
  int _elapsedSec = 0;
  bool _running = false;
  int _slideCounter = 1;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleTimer() {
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

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          GlassCard(
            palette: p,
            child: Row(
              children: [
                Icon(Icons.slideshow_rounded, color: p.accent, size: 22),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PRESENTATION REMOTE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.textMuted)),
                    Text('Slide $_slideCounter  •  ${_fmt(_elapsedSec)}',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textPrimary)),
                  ],
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _toggleTimer,
                  icon: Icon(_running ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 16),
                  label: Text(_running ? 'Pause' : 'Timer'),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Reset Timer',
                  onPressed: () {
                    _timer?.cancel();
                    setState(() {
                      _running = false;
                      _elapsedSec = 0;
                      _slideCounter = 1;
                    });
                  },
                  icon: Icon(Icons.refresh_rounded, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _bigSlidePad(
                    p,
                    icon: Icons.arrow_back_rounded,
                    label: 'PREVIOUS',
                    accent: p.textMuted,
                    onTap: () => _send('prev', delta: -1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: _bigSlidePad(
                    p,
                    icon: Icons.arrow_forward_rounded,
                    label: 'NEXT SLIDE',
                    accent: p.accent,
                    onTap: () => _send('next', delta: 1),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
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

  Widget _bigSlidePad(
    DeckPalette p, {
    required IconData icon,
    required String label,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          color: p.surfaceGlass,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.4),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 52, color: accent),
            const SizedBox(height: 10),
            Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 1.0, color: p.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _ctrlBtn(DeckPalette p, IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: p.accent),
      label: Text(label, style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600)),
    );
  }
}
