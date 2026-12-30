import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'macos_chrome.dart';
import 'motion_kit.dart';

/// Layout 2: Persistent Tablet Command Cockpit rail (visible on wide screens >= 840dp).
/// Keeps live telemetry, volume/brightness sliders, media transport, and top 6 macros
/// accessible beside Live Mirror, Laser & Draw, Trackpad, Audio, or Pocket.
class TabletCockpitRail extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final VoidCallback onCollapse;

  const TabletCockpitRail({
    super.key,
    required this.conn,
    required this.palette,
    required this.onCollapse,
  });

  @override
  State<TabletCockpitRail> createState() => _TabletCockpitRailState();
}

class _TabletCockpitRailState extends State<TabletCockpitRail> {
  double? _dragVol;
  double? _dragBright;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final snap = widget.conn.snapshot;
    final reduce = widget.conn.reduceMotion;
    final volVal = _dragVol ?? snap.volume.toDouble().clamp(0.0, 100.0);
    final brightVal = _dragBright ?? snap.brightness.toDouble().clamp(0.0, 100.0);
    final topActions = snap.actions.take(6).toList();

    return Container(
      width: 288,
      margin: const EdgeInsets.fromLTRB(12, 10, 0, 12),
      child: GlassCard(
        palette: p,
        radius: 22,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cockpit Header
            Row(
              children: [
                Icon(Icons.dashboard_customize_rounded, size: 16, color: p.accent),
                const SizedBox(width: 7),
                Text(
                  'COMMAND COCKPIT',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: p.textMuted,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: 'Hide Cockpit Rail',
                    onPressed: widget.onCollapse,
                    icon: Icon(Icons.chevron_left_rounded, size: 18, color: p.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Live Telemetry Trio (OdometerNumber + tabular-nums)
            Row(
              children: [
                Expanded(child: _metricTile(p, 'CPU', snap.cpuPct.round(), '%', p.accent, reduce)),
                const SizedBox(width: 6),
                Expanded(child: _metricTile(p, 'RAM', snap.ramPct.round(), '%', p.warn, reduce)),
                const SizedBox(width: 6),
                Expanded(
                  child: _metricTile(
                    p,
                    snap.batteryCharging ? 'CHG' : 'BAT',
                    snap.batteryPct,
                    '%',
                    snap.batteryPct <= 20 ? p.danger : p.good,
                    reduce,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Volume & Brightness Precision Sliders
            _sliderRow(
              p,
              icon: snap.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              label: 'Volume',
              value: volVal,
              onChanged: (v) {
                setState(() => _dragVol = v);
                widget.conn.setVolume(v.round(), live: true);
              },
              onChangeEnd: (v) {
                widget.conn.setVolume(v.round());
                setState(() => _dragVol = null);
              },
            ),
            const SizedBox(height: 6),
            _sliderRow(
              p,
              icon: Icons.brightness_6_rounded,
              label: 'Brightness',
              value: brightVal,
              onChanged: (v) {
                setState(() => _dragBright = v);
                widget.conn.setBrightness(v.round(), live: true);
              },
              onChangeEnd: (v) {
                widget.conn.setBrightness(v.round());
                setState(() => _dragBright = null);
              },
            ),
            const SizedBox(height: 10),

            // Compact Media Transport Strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.subtleBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    snap.mediaTitle.isNotEmpty ? snap.mediaTitle : 'No active media',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _miniTransportBtn(p, Icons.skip_previous_rounded, 'Previous', () {
                        widget.conn.triggerHaptic();
                        widget.conn.mediaAction('prev');
                      }),
                      _miniTransportBtn(
                        p,
                        snap.mediaPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        'Play / Pause',
                        () {
                          widget.conn.triggerHaptic();
                          widget.conn.mediaAction('play_pause');
                        },
                        highlighted: true,
                      ),
                      _miniTransportBtn(p, Icons.skip_next_rounded, 'Next', () {
                        widget.conn.triggerHaptic();
                        widget.conn.mediaAction('next');
                      }),
                      _miniTransportBtn(
                        p,
                        snap.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        'Toggle Mic',
                        () {
                          widget.conn.triggerHaptic();
                          widget.conn.toggleDesktop('mic_mute');
                        },
                        danger: snap.micMuted,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Top 6 Quick Macro Keys
            Text(
              'QUICK MACROS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: topActions.isEmpty
                  ? Center(
                      child: Text(
                        'Pair laptop to load shortcuts',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    )
                  : GridView.builder(
                      padding: EdgeInsets.zero,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 2.1,
                      ),
                      itemCount: topActions.length,
                      itemBuilder: (context, idx) {
                        final act = topActions[idx];
                        final id = (act['id'] ?? '').toString();
                        final label = (act['label'] ?? act['name'] ?? 'Action').toString();
                        return InkWell(
                          onTap: () {
                            widget.conn.triggerHaptic(heavy: true);
                            if (id.isNotEmpty) widget.conn.launchAction(id);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: p.subtleBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                Icon(Icons.bolt_rounded, size: 14, color: p.accent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricTile(DeckPalette p, String label, int val, String suffix, Color color, bool reduce) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: p.subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: p.textMuted)),
          const SizedBox(height: 2),
          OdometerNumber(
            value: val,
            suffix: suffix,
            reduceMotion: reduce,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sliderRow(
    DeckPalette p, {
    required IconData icon,
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    return Column(
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: p.accent),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.textPrimary)),
            const Spacer(),
            Text(
              '${value.round()}%',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SizedBox(
          height: 28,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: value,
              min: 0,
              max: 100,
              activeColor: p.accent,
              inactiveColor: p.border,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniTransportBtn(
    DeckPalette p,
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool highlighted = false,
    bool danger = false,
  }) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 44,
          height: 36,
          decoration: BoxDecoration(
            color: highlighted
                ? p.accent
                : (danger ? p.danger.withValues(alpha: 0.18) : p.cardBg),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: highlighted
                  ? p.accent
                  : (danger ? p.danger.withValues(alpha: 0.5) : p.border),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: highlighted ? Colors.white : (danger ? p.danger : p.textPrimary),
          ),
        ),
      ),
    );
  }
}
