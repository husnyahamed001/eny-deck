import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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
  double _liveLevel = 0.0;
  String? _streamError;
  HttpClient? _httpClient;
  StreamSubscription<List<int>>? _streamSub;
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  }

  @override
  void dispose() {
    _stopStream(updateState: false);
    _waveCtrl.dispose();
    super.dispose();
  }

  Future<void> _startStream() async {
    await _stopStream(updateState: false);
    final host = widget.conn.activeHost;
    if (host == null || kIsWeb) {
      setState(() {
        _listening = false;
        _streamError = host == null ? 'Connect to a host first' : 'Audio stream unavailable on web';
      });
      return;
    }

    setState(() {
      _listening = true;
      _streamError = null;
      _liveLevel = 0.25;
    });
    if (!_waveCtrl.isAnimating) {
      _waveCtrl.repeat();
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    _httpClient = client;
    try {
      final uri = Uri.parse(
        '${host.baseUrl(usbDirect: widget.conn.usbDirect)}/api/deck/audio/stream?buffer_ms=$_bufferMs',
      );
      final req = await client.getUrl(uri);
      if (host.token.isNotEmpty) {
        req.headers.set('X-Deck-Token', host.token);
        req.headers.set('X-ENY-Pair-Token', host.token);
      }
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      if (!mounted || !_listening) {
        client.close(force: true);
        return;
      }
      _streamSub = resp.listen(
        (chunk) {
          if (!mounted || !_listening || chunk.length < 4) return;
          // Sample 16-bit PCM bytes for a lightweight live amplitude meter.
          var peak = 0;
          final step = math.max(2, (chunk.length ~/ 64) * 2);
          for (var i = 0; i + 1 < chunk.length; i += step) {
            var sample = chunk[i] | (chunk[i + 1] << 8);
            if (sample >= 32768) sample -= 65536;
            final absVal = sample.abs();
            if (absVal > peak) peak = absVal;
          }
          final norm = (peak / 24000.0).clamp(0.18, 1.0);
          _liveLevel = (_liveLevel * 0.65) + (norm * 0.35);
        },
        onError: (_) {
          if (mounted) {
            _stopStream(error: 'Audio stream disconnected');
          }
        },
        onDone: () {
          if (mounted && _listening) {
            _stopStream(error: 'Audio stream ended');
          }
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (mounted) {
        _stopStream(error: 'Could not connect to laptop audio stream');
      }
    }
  }

  Future<void> _stopStream({bool updateState = true, String? error}) async {
    final sub = _streamSub;
    _streamSub = null;
    await sub?.cancel();
    _httpClient?.close(force: true);
    _httpClient = null;
    if (_waveCtrl.isAnimating) {
      _waveCtrl.stop();
    }
    if (updateState && mounted) {
      setState(() {
        _listening = false;
        _liveLevel = 0.0;
        _streamError = error;
      });
    }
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
                    widget.conn.triggerHaptic(heavy: true);
                    if (v) {
                      _startStream();
                    } else {
                      _stopStream();
                    }
                  },
                ),
              ],
            ),
          ),
          if (_streamError != null) ...[
            const SizedBox(height: 6),
            Text(
              _streamError!,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.danger),
            ),
          ],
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
                  level: _liveLevel,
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
          widget.conn.triggerHaptic();
          setState(() => _bufferMs = ms);
          if (_listening) {
            _startStream();
          }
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
  final double level;
  final Color color;
  final Color muted;

  const _StereoWavePainter({
    required this.phase,
    required this.active,
    this.level = 0.6,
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
      final env = ((math.sin(phase + i * 0.45) + 1) / 2) * ((math.cos(phase * 0.7 + i * 0.22) + 1) / 2);
      final norm = active
          ? (0.18 + (0.78 * level.clamp(0.2, 1.0)) * env)
          : 0.14;
      final h = (size.height * norm).clamp(4.0, size.height);
      final y0 = (size.height - h) / 2;
      canvas.drawLine(Offset(x, y0), Offset(x, y0 + h), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StereoWavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.active != active || oldDelegate.level != level;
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

  @override
  void dispose() {
    if (_micLive) {
      widget.conn.setWirelessMicState(active: false, noiseGate: _noiseGate);
    }
    super.dispose();
  }

  void _setLive(bool next) {
    if (_micLive == next) return;
    widget.conn.triggerHaptic(heavy: true);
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
                  widget.conn.triggerHaptic(heavy: true);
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
