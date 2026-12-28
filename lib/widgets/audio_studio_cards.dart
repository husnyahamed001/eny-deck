import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'macos_chrome.dart';

class LiveAudioStreamCard extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const LiveAudioStreamCard({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<LiveAudioStreamCard> createState() => _LiveAudioStreamCardState();
}

class _LiveAudioStreamCardState extends State<LiveAudioStreamCard> with SingleTickerProviderStateMixin {
  bool _listening = false;
  int _bufferMs = 45;
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final status = widget.conn.audioBridgeStatus;
    final wasapiReady = status['wasapi_ready'] == true;
    final rateHz = status['sample_rate'] ?? 48000;
    final lat = widget.conn.latencyMs ?? _bufferMs;

    return GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.spatial_audio_off_rounded, size: 16, color: p.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text('LIVE LAPTOP AUDIO STREAM (WASAPI)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: p.subtleBg,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: p.border),
                ),
                child: Text('${(rateHz is num ? (rateHz / 1000).round() : 48)}kHz • ${lat}ms', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: p.accent)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _listening ? p.accentSoft : p.subtleBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _listening ? p.accent : p.border),
            ),
            child: Row(
              children: [
                Icon(_listening ? Icons.headphones_rounded : Icons.headset_off_outlined, size: 18, color: _listening ? p.accent : p.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _listening ? 'Listening on This Device' : 'Stream PC Audio to Tablet / iPhone',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                  ),
                ),
                Switch(
                  value: _listening,
                  activeThumbColor: p.accent,
                  onChanged: (v) {
                    HapticFeedback.mediumImpact();
                    setState(() => _listening = v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: _waveCtrl,
              builder: (context, _) => CustomPaint(
                painter: _StereoWavePainter(
                  phase: _waveCtrl.value * math.pi * 2,
                  active: _listening,
                  color: p.accent,
                  muted: p.textMuted.withValues(alpha: 0.28),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _bufPill(p, 25, '25ms Low'),
              const SizedBox(width: 6),
              _bufPill(p, 45, '45ms Balanced'),
              const SizedBox(width: 6),
              _bufPill(p, 80, '80ms Safe'),
            ],
          ),
          if (!wasapiReady) ...[
            const SizedBox(height: 8),
            Text(
              'Tip: Install pyaudiowpatch in eNY island Python env for full system WASAPI loopback.',
              style: TextStyle(fontSize: 10.5, color: p.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bufPill(DeckPalette p, int ms, String label) {
    final sel = _bufferMs == ms;
    return Expanded(
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _bufferMs = ms);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? p.accentSoft : p.subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? p.accent : p.border),
          ),
          child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? p.accent : p.textMuted)),
        ),
      ),
    );
  }
}

class _StereoWavePainter extends CustomPainter {
  final double phase;
  final bool active;
  final Color color;
  final Color muted;

  const _StereoWavePainter({
    required this.phase,
    required this.active,
    required this.color,
    required this.muted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 36;
    final barW = (size.width / bars) * 0.55;
    final paint = Paint()
      ..color = active ? color : muted
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barW;

    for (var i = 0; i < bars; i++) {
      final x = (i + 0.5) * (size.width / bars);
      final norm = active
          ? (0.25 + 0.72 * ((math.sin(phase + i * 0.45) + 1) / 2) * ((math.cos(phase * 0.7 + i * 0.22) + 1) / 2))
          : 0.14;
      final h = (size.height * norm).clamp(4.0, size.height);
      final y0 = (size.height - h) / 2;
      canvas.drawLine(Offset(x, y0), Offset(x, y0 + h), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StereoWavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.active != active;
}

class WirelessMicCard extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const WirelessMicCard({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<WirelessMicCard> createState() => _WirelessMicCardState();
}

class _WirelessMicCardState extends State<WirelessMicCard> {
  bool _micLive = false;
  bool _pushToTalk = false;
  bool _noiseGate = true;

  void _setLive(bool next) {
    if (_micLive == next) return;
    HapticFeedback.mediumImpact();
    setState(() => _micLive = next);
    widget.conn.setWirelessMicState(active: next, noiseGate: _noiseGate);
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
              Icon(Icons.mic_none_rounded, size: 16, color: p.accent),
              const SizedBox(width: 7),
              Text('WIRELESS PC MIC', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              Text(_micLive ? 'LIVE' : 'STANDBY', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _micLive ? p.good : p.textMuted)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              GestureDetector(
                onTap: _pushToTalk ? null : () => _setLive(!_micLive),
                onTapDown: _pushToTalk ? (_) => _setLive(true) : null,
                onTapUp: _pushToTalk ? (_) => _setLive(false) : null,
                onTapCancel: _pushToTalk ? () => _setLive(false) : null,
                child: AnimatedContainer(
                  duration: DeckMotion.springFast,
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _micLive ? p.accentSoft : p.subtleBg,
                    border: Border.all(color: _micLive ? p.accent : p.border, width: _micLive ? 2.2 : 1.2),
                  ),
                  child: Icon(_micLive ? Icons.mic_rounded : Icons.mic_off_outlined, size: 28, color: _micLive ? p.accent : p.textMuted),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pushToTalk ? 'Hold Mic Button to Talk' : (_micLive ? 'Streaming Voice to Laptop' : 'Tap Mic to Go Live'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: _micLive ? 0.68 : 0.06,
                        minHeight: 7,
                        backgroundColor: p.subtleBg,
                        valueColor: AlwaysStoppedAnimation(_micLive ? p.good : p.textMuted),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          label: const Text('Push-to-Talk'),
                          selected: _pushToTalk,
                          selectedColor: p.accentSoft,
                          onSelected: (v) {
                            setState(() {
                              _pushToTalk = v;
                              if (v) _micLive = false;
                            });
                            widget.conn.setWirelessMicState(active: _micLive, noiseGate: _noiseGate);
                          },
                        ),
                        FilterChip(
                          label: const Text('Noise Gate'),
                          selected: _noiseGate,
                          selectedColor: p.accentSoft,
                          onSelected: (v) {
                            setState(() => _noiseGate = v);
                            widget.conn.setWirelessMicState(active: _micLive, noiseGate: _noiseGate);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class InstantSoundpadCard extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const InstantSoundpadCard({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<InstantSoundpadCard> createState() => _InstantSoundpadCardState();
}

class _InstantSoundpadCardState extends State<InstantSoundpadCard> {
  String? _flashingId;

  IconData _iconFor(String key) {
    switch (key) {
      case 'notifications':
        return Icons.notifications_active_outlined;
      case 'celebration':
        return Icons.celebration_outlined;
      case 'air':
        return Icons.air_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'verified':
        return Icons.verified_outlined;
      case 'music_note':
        return Icons.music_note_rounded;
      default:
        return Icons.audiotrack_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final rawPads = widget.conn.audioBridgeStatus['soundpad'];
    final pads = (rawPads is List && rawPads.isNotEmpty)
        ? rawPads.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const [
            {'id': 'chime', 'label': 'Chime', 'icon': 'notifications'},
            {'id': 'applause', 'label': 'Applause', 'icon': 'celebration'},
            {'id': 'whoosh', 'label': 'Whoosh', 'icon': 'air'},
            {'id': 'alert', 'label': 'Alert', 'icon': 'warning'},
            {'id': 'success', 'label': 'Success', 'icon': 'verified'},
            {'id': 'drumroll', 'label': 'Drum Roll', 'icon': 'music_note'},
          ];

    return GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq_rounded, size: 16, color: p.accent),
              const SizedBox(width: 7),
              Text('INSTANT SOUNDPAD', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            ],
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.55,
            ),
            itemCount: pads.length,
            itemBuilder: (context, idx) {
              final pad = pads[idx];
              final id = (pad['id'] ?? '').toString();
              final label = (pad['label'] ?? 'Cue').toString();
              final icon = (pad['icon'] ?? 'audiotrack').toString();
              final flashing = _flashingId == id;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  setState(() => _flashingId = id);
                  widget.conn.playSoundpad(id);
                  Future.delayed(const Duration(milliseconds: 240), () {
                    if (mounted && _flashingId == id) {
                      setState(() => _flashingId = null);
                    }
                  });
                },
                child: AnimatedContainer(
                  duration: DeckMotion.springFast,
                  decoration: BoxDecoration(
                    color: flashing ? p.accentSoft : p.subtleBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: flashing ? p.accent : p.border),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(_iconFor(icon), size: 20, color: flashing ? p.accent : p.textPrimary),
                      const SizedBox(height: 4),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
