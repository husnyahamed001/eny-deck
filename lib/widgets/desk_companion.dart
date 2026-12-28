import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/standby_clock.dart';
import '../screens/teleprompter_view.dart';
import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'macos_chrome.dart';
import 'telemetry_ring.dart';

/// Pomodoro, 20-20-20 Eye Break, Hydration Counter, OLED StandBy Clock (D5)
/// & Teleprompter Launcher (D4).
class DeskCompanionCard extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const DeskCompanionCard({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<DeskCompanionCard> createState() => _DeskCompanionCardState();
}

class _DeskCompanionCardState extends State<DeskCompanionCard> {
  static const _kHydrationKey = 'eny_deck_hydration_cups';
  static const _kScriptKey = 'eny_deck_teleprompter_script';

  int _focusTotalSec = 25 * 60;
  int _focusRemainingSec = 25 * 60;
  bool _focusRunning = false;

  int _eyeRemainingSec = 20 * 60;
  bool _eyeRunning = false;

  int _cups = 0;
  String _script = 'Welcome to eNY Deck. Tap Edit Script to write your presentation notes, adjust scroll speed, or toggle Flip-Mirror mode.';
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      bool dirty = false;
      String? completedMsg;
      if (_focusRunning && _focusRemainingSec > 0) {
        _focusRemainingSec--;
        dirty = true;
        if (_focusRemainingSec == 0) {
          _focusRunning = false;
          widget.conn.triggerHaptic(heavy: true);
          completedMsg = 'Focus session complete! Time for a short break.';
        }
      }
      if (_eyeRunning && _eyeRemainingSec > 0) {
        _eyeRemainingSec--;
        dirty = true;
        if (_eyeRemainingSec == 0) {
          _eyeRunning = false;
          widget.conn.triggerHaptic(heavy: true);
          completedMsg = '20-20-20 Eye Break: look 20 ft away for 20 seconds.';
        }
      }
      if (dirty) setState(() {});
      if (completedMsg != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(completedMsg), duration: const Duration(seconds: 5)),
        );
      }
    });
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _cups = prefs.getInt(_kHydrationKey) ?? 0;
      _script = prefs.getString(_kScriptKey) ?? _script;
    });
  }

  Future<void> _saveHydration(int next) async {
    setState(() => _cups = next.clamp(0, 20));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kHydrationKey, _cups);
  }

  Future<void> _openTeleprompter() async {
    final updated = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => TeleprompterScreen(palette: widget.palette, initialScript: _script, conn: widget.conn),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _script = updated);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kScriptKey, updated);
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.spa_outlined, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('DESK COMPANION', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              _miniPreset(p, '15m', _focusTotalSec == 15 * 60, () {
                setState(() {
                  _focusTotalSec = 15 * 60;
                  _focusRemainingSec = _focusTotalSec;
                  _focusRunning = false;
                });
              }),
              const SizedBox(width: 5),
              _miniPreset(p, '25m', _focusTotalSec == 25 * 60, () {
                setState(() {
                  _focusTotalSec = 25 * 60;
                  _focusRemainingSec = _focusTotalSec;
                  _focusRunning = false;
                });
              }),
              const SizedBox(width: 5),
              _miniPreset(p, '45m', _focusTotalSec == 45 * 60, () {
                setState(() {
                  _focusTotalSec = 45 * 60;
                  _focusRemainingSec = _focusTotalSec;
                  _focusRunning = false;
                });
              }),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              GestureDetector(
                onTap: () {
                  widget.conn.triggerHaptic();
                  setState(() => _focusRunning = !_focusRunning);
                },
                onLongPress: () => setState(() {
                  _focusRunning = false;
                  _focusRemainingSec = _focusTotalSec;
                }),
                child: TelemetryRing(
                  progress: _focusRemainingSec / _focusTotalSec,
                  valueText: _fmt(_focusRemainingSec),
                  label: _focusRunning ? 'Focus · Active' : 'Focus · Tap',
                  subLabel: 'Hold to reset',
                  color: p.accent,
                  palette: p,
                  size: 86,
                ),
              ),
              GestureDetector(
                onTap: () {
                  widget.conn.triggerHaptic();
                  setState(() => _eyeRunning = !_eyeRunning);
                },
                onLongPress: () => setState(() {
                  _eyeRunning = false;
                  _eyeRemainingSec = 20 * 60;
                }),
                child: TelemetryRing(
                  progress: _eyeRemainingSec / (20 * 60),
                  valueText: _fmt(_eyeRemainingSec),
                  label: _eyeRunning ? '20-20-20 · On' : 'Eye Break',
                  subLabel: 'Look 20ft · 20s',
                  color: p.good,
                  palette: p,
                  size: 86,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: p.subtleBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Icon(Icons.water_drop_outlined, size: 16, color: p.accent),
                const SizedBox(width: 8),
                Text('Hydration: $_cups / 8 cups', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    widget.conn.triggerHaptic();
                    _saveHydration(_cups + 1);
                  },
                  child: const Text('+1 Cup'),
                ),
                if (_cups > 0)
                  IconButton(
                    tooltip: 'Reset cups',
                    onPressed: () => _saveHydration(0),
                    icon: Icon(Icons.refresh_rounded, size: 15, color: p.textMuted),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => StandByClockScreen(conn: widget.conn, palette: p),
                      ),
                    );
                  },
                  icon: const Icon(Icons.access_time_rounded, size: 15),
                  label: const Text('StandBy Clock'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openTeleprompter,
                  icon: const Icon(Icons.subtitles_outlined, size: 15),
                  label: const Text('Teleprompter'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniPreset(DeckPalette p, String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? p.accentSoft : p.subtleBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? p.accent : p.border),
        ),
        child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: active ? p.textPrimary : p.textMuted)),
      ),
    );
  }
}
