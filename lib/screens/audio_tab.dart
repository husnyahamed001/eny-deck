import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/audio_studio_cards.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';

class AudioMixerTabView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final bool isWide;

  const AudioMixerTabView({
    super.key,
    required this.conn,
    required this.palette,
    required this.isWide,
  });

  @override
  State<AudioMixerTabView> createState() => _AudioMixerTabViewState();
}

class _AudioMixerTabViewState extends State<AudioMixerTabView> {
  final Map<String, double> _dragging = {};
  String _mixerFilter = '';

  @override
  void initState() {
    super.initState();
    widget.conn.refreshAudioMixer();
    widget.conn.refreshAudioBridgeStatus();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conn;
    final p = widget.palette;

    final outputCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speaker_group_outlined, size: 16, color: p.accent),
              const SizedBox(width: 7),
              Text('OUTPUT DEVICE SWITCHER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              IconButton(
                tooltip: 'Refresh Audio Mixer',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  c.refreshAudioMixer();
                  c.refreshAudioBridgeStatus();
                },
                icon: Icon(Icons.refresh_rounded, size: 17, color: p.accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SkeletonHandoff(
            loading: c.connState == DeckConnState.connecting && c.audioOutputs.isEmpty,
            height: 44,
            baseColor: p.subtleBg,
            highlightColor: p.accentSoft,
            reduceMotion: c.reduceMotion,
            child: c.audioOutputs.isEmpty
                ? Text('Tap Refresh once connected to load Windows audio outputs.', style: TextStyle(fontSize: 12, color: p.textMuted))
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: c.audioOutputs.map((dev) {
                      final isDef = dev['is_default'] == true || dev['default'] == true;
                      final id = (dev['id'] ?? '').toString();
                      final name = (dev['name'] ?? 'Audio Device').toString();
                      return ChoiceChip(
                        label: Text(name),
                        selected: isDef,
                        selectedColor: p.accentSoft,
                        onSelected: (_) {
                          c.triggerHaptic();
                          c.setAudioOutput(id);
                        },
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );

    final mixerCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, size: 16, color: p.accent),
              const SizedBox(width: 7),
              Text('PER-APP VOLUME MIXER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              UnrollingSearchBar(
                hintText: 'Filter apps...',
                accent: p.accent,
                surfaceColor: p.subtleBg,
                borderColor: p.border,
                textColor: p.textPrimary,
                mutedColor: p.textMuted,
                reduceMotion: c.reduceMotion,
                onChanged: (q) => setState(() => _mixerFilter = q.trim().toLowerCase()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (c.audioSessions.isEmpty)
            Text('No active Windows audio apps detected yet. Play audio in Chrome, Spotify, or VS Code and tap Refresh.',
                style: TextStyle(fontSize: 12, color: p.textMuted))
          else
            Column(
              children: c.audioSessions.where((s) {
                if (_mixerFilter.isEmpty) return true;
                final hay = '${s['display_name'] ?? ''} ${s['name'] ?? ''} ${s['app'] ?? ''}'.toLowerCase();
                return hay.contains(_mixerFilter);
              }).map((s) {
                final appKey = (s['app'] ?? s['name'] ?? 'App').toString();
                final label = (s['display_name'] ?? s['name'] ?? appKey).toString();
                final muted = s['muted'] == true;
                final rawVol = (s['volume'] is num) ? (s['volume'] as num).toDouble() : 100.0;
                final curVol = (_dragging[appKey] ?? rawVol).clamp(0.0, 100.0);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.subtleBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: muted ? 'Unmute $label' : 'Mute $label',
                          onPressed: () {
                            c.triggerHaptic();
                            c.setAppVolume(appKey, mute: !muted);
                          },
                          icon: Icon(
                            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            size: 18,
                            color: muted ? p.warn : p.accent,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                                    ),
                                  ),
                                  if (!muted && curVol > 0) ...[
                                    LiveEqBars(
                                      active: true,
                                      color: p.accent,
                                      barCount: 3,
                                      height: 11,
                                      reduceMotion: c.reduceMotion,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  muted
                                      ? Text('Muted', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.warn))
                                      : OdometerNumber(
                                          value: curVol,
                                          suffix: '%',
                                          reduceMotion: c.reduceMotion,
                                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textMuted),
                                        ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LiquidSliderPill(
                                value: curVol,
                                accent: muted ? p.warn : p.accent,
                                trackColor: p.cardBg,
                                borderColor: p.border,
                                reduceMotion: c.reduceMotion,
                                onChanged: (v) => setState(() => _dragging[appKey] = v),
                                onChangeEnd: (v) {
                                  c.triggerHaptic();
                                  c.setAppVolume(appKey, level: v.round());
                                  setState(() => _dragging.remove(appKey));
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );

    final streamCard = LiveAudioStreamCard(conn: c, palette: p);
    final micCard = WirelessMicCard(conn: c, palette: p);
    final soundpadCard = InstantSoundpadCard(conn: c, palette: p);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: widget.isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      streamCard,
                      const SizedBox(height: 12),
                      outputCard,
                      const SizedBox(height: 12),
                      mixerCard,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      micCard,
                      const SizedBox(height: 12),
                      soundpadCard,
                    ],
                  ),
                ),
              ],
            )
          : Column(
              children: [
                streamCard,
                const SizedBox(height: 12),
                micCard,
                const SizedBox(height: 12),
                soundpadCard,
                const SizedBox(height: 12),
                outputCard,
                const SizedBox(height: 12),
                mixerCard,
              ],
            ),
    );
  }
}
