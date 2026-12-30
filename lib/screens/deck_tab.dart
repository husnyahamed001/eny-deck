import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/desk_companion.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';
import '../widgets/presenter_sheet.dart';
import '../widgets/telemetry_ring.dart';
import '../widgets/window_manager_sheet.dart';

class DeckTabView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final bool isWide;
  final bool isCompact;

  const DeckTabView({
    super.key,
    required this.conn,
    required this.palette,
    required this.isWide,
    required this.isCompact,
  });

  @override
  State<DeckTabView> createState() => _DeckTabViewState();
}

class _DeckTabViewState extends State<DeckTabView> {
  double? _dragBrightness;
  double? _dragVolume;
  bool _trackLoved = false;

  @override
  void initState() {
    super.initState();
    widget.conn.refreshAudioMixer();
    widget.conn.fetchLyricsIfNeeded();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conn;
    final p = widget.palette;
    final snap = c.snapshot;
    final brVal = (_dragBrightness ?? snap.brightness.toDouble()).clamp(0.0, 100.0);
    final volVal = (_dragVolume ?? snap.volume.toDouble()).clamp(0.0, 100.0);

    final telemetryCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed_rounded, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('SYSTEM TELEMETRY', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              if (snap.activeWindowProcess.isNotEmpty)
                Text(
                  snap.activeWindowProcess,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: p.accent),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SkeletonHandoff(
            loading: c.connState == DeckConnState.connecting,
            height: widget.isCompact ? 92 : 104,
            baseColor: p.subtleBg,
            highlightColor: p.accentSoft,
            reduceMotion: c.reduceMotion,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                TelemetryRing(
                  progress: snap.cpuPct / 100.0,
                  valueText: '${snap.cpuPct.round()}%',
                  numericValue: snap.cpuPct,
                  reduceMotion: c.reduceMotion,
                  label: 'CPU',
                  color: p.accent,
                  palette: p,
                  size: widget.isCompact ? 68 : 78,
                ),
                TelemetryRing(
                  progress: snap.ramPct / 100.0,
                  valueText: '${snap.ramPct.round()}%',
                  numericValue: snap.ramPct,
                  reduceMotion: c.reduceMotion,
                  label: 'RAM',
                  color: const Color(0xFF818CF8),
                  palette: p,
                  size: widget.isCompact ? 68 : 78,
                ),
                TelemetryRing(
                  progress: snap.batteryPct / 100.0,
                  valueText: '${snap.batteryPct}%',
                  numericValue: snap.batteryPct,
                  reduceMotion: c.reduceMotion,
                  label: 'Battery',
                  subLabel: snap.batteryCharging ? 'Charging' : null,
                  color: p.good,
                  palette: p,
                  size: widget.isCompact ? 68 : 78,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final slidersCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LAPTOP HARDWARE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
          const SizedBox(height: 10),
          _sliderRow(
            p,
            icon: Icons.wb_sunny_outlined,
            label: 'Brightness',
            value: brVal,
            onChanged: (v) {
              setState(() => _dragBrightness = v);
              c.setBrightness(v.round(), live: true);
            },
            onChangeEnd: (v) {
              c.triggerHaptic();
              c.setBrightness(v.round());
              setState(() => _dragBrightness = null);
            },
          ),
          const SizedBox(height: 8),
          _sliderRow(
            p,
            icon: snap.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            label: 'Master Volume',
            value: volVal,
            onChanged: (v) {
              setState(() => _dragVolume = v);
              c.setVolume(v.round(), live: true);
            },
            onChangeEnd: (v) {
              c.triggerHaptic();
              c.setVolume(v.round());
              setState(() => _dragVolume = null);
            },
          ),
        ],
      ),
    );

    final togglesCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DESKTOP CONTROLS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _toggleTile(p, Icons.lock_outline_rounded, 'Lock', false, () => c.powerAction('lock')),
              _toggleTile(p, Icons.bedtime_outlined, 'Sleep', false, () => c.powerAction('sleep')),
              _toggleTile(p, Icons.coffee_outlined, 'Awake', snap.awakeActive, () => c.toggleDesktop('awake')),
              _toggleTile(p, Icons.mic_off_outlined, 'Mic Mute', snap.micMuted, () => c.toggleDesktop('mic_mute')),
              _toggleTile(p, Icons.desktop_windows_outlined, 'Clean Desk', !snap.desktopIconsVisible, () => c.toggleDesktop('desktop_icons')),
              _toggleTile(
                p,
                snap.islandVisible ? Icons.visibility_rounded : Icons.visibility_off_outlined,
                snap.islandVisible ? 'Notch ON' : 'Notch OFF',
                !snap.islandVisible,
                () => c.toggleDesktop('island_notch'),
              ),
              _toggleTile(p, Icons.apps_rounded, 'Windows', false, () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => WindowManagerSheet(conn: c, palette: p),
                );
              }),
              _toggleTile(p, Icons.slideshow_rounded, 'Presenter', false, () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => PresenterSheet(conn: c, palette: p),
                );
              }),
              _toggleTile(p, Icons.upload_rounded, 'Send Clip', false, () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final txt = data?.text?.trim() ?? '';
                if (txt.isEmpty) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device clipboard is empty')));
                  }
                  return;
                }
                await c.pushClipboardToLaptop(txt);
                if (!context.mounted) return;
                final isUrl = txt.startsWith('http://') || txt.startsWith('https://');
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(isUrl ? 'URL sent to laptop clipboard' : 'Sent to laptop clipboard'),
                    action: isUrl
                        ? SnackBarAction(label: 'Open on PC', onPressed: () => c.openUrlOnLaptop(txt))
                        : null,
                  ),
                );
              }),
              _toggleTile(p, Icons.download_rounded, 'Get Clip', false, () async {
                final txt = await c.pullLatestClipboardFromLaptop();
                if (!context.mounted) return;
                if (txt == null || txt.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Laptop clipboard is empty')));
                  return;
                }
                await Clipboard.setData(ClipboardData(text: txt));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied laptop clipboard to device')));
              }),
              _toggleTile(p, Icons.open_in_browser_rounded, 'Open URL', false, () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final clip = data?.text?.trim() ?? '';
                if (clip.startsWith('http://') || clip.startsWith('https://')) {
                  final ok = await c.openUrlOnLaptop(clip);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(ok ? 'Opened URL on laptop' : 'Could not open URL')),
                    );
                  }
                  return;
                }
                if (!context.mounted) return;
                final ctrl = TextEditingController(text: 'https://');
                final url = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: p.surfaceSolid,
                    title: Text('Open Link on Laptop', style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                    content: TextField(
                      controller: ctrl,
                      autofocus: true,
                      keyboardType: TextInputType.url,
                      style: TextStyle(color: p.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'https://example.com',
                        hintStyle: TextStyle(color: p.textMuted),
                      ),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()), child: const Text('Open')),
                    ],
                  ),
                );
                ctrl.dispose();
                if (url != null && url.isNotEmpty) {
                  await c.openUrlOnLaptop(url);
                }
              }),
              _toggleTile(p, Icons.notifications_active_outlined, 'Ping PC', false, c.pingLaptop),
            ],
          ),
          if (snap.actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('QUICK LAUNCH', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: p.textMuted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: snap.actions.map((a) {
                return _toggleTile(
                  p,
                  Icons.bolt_rounded,
                  (a['name'] ?? 'Run').toString(),
                  false,
                  () => c.launchAction((a['id'] ?? '').toString()),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );

    final mediaCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.music_note_rounded, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('LAPTOP MEDIA CONTROL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              LiveEqBars(
                active: snap.mediaPlaying,
                color: p.accent,
                barCount: 4,
                height: 14,
                reduceMotion: c.reduceMotion,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accent.withValues(alpha: 0.4)),
                ),
                child: Icon(Icons.album_rounded, color: p.accent, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DecodeText(
                      text: snap.mediaTitle.isNotEmpty ? snap.mediaTitle : 'Nothing Playing on Laptop',
                      maxLines: 1,
                      reduceMotion: c.reduceMotion,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      snap.mediaArtist.isNotEmpty ? snap.mediaArtist : 'Controls Spotify, YouTube, or eNY Music',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              LiquidBurstButton(
                active: _trackLoved,
                activeIcon: Icons.favorite_rounded,
                inactiveIcon: Icons.favorite_border_rounded,
                activeColor: const Color(0xFFF43F5E),
                inactiveColor: p.textMuted,
                reduceMotion: c.reduceMotion,
                onTap: () {
                  c.triggerHaptic();
                  setState(() => _trackLoved = !_trackLoved);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () {
                  c.triggerHaptic();
                  c.mediaAction('prev');
                },
                icon: Icon(Icons.skip_previous_rounded, color: p.textPrimary),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  c.triggerHaptic();
                  c.mediaAction('play_pause');
                },
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(14),
                  backgroundColor: p.accent,
                  foregroundColor: Colors.black,
                ),
                child: Icon(snap.mediaPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 22),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () {
                  c.triggerHaptic();
                  c.mediaAction('next');
                },
                icon: Icon(Icons.skip_next_rounded, color: p.textPrimary),
              ),
            ],
          ),
          if (c.syncedLyricsLines.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: p.subtleBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                c.syncedLyricsLines.first,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: p.textMuted),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text('AMBIENT SOUNDSCAPES', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: p.textMuted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _ambienceChip(p, 'rain', 'Rain', Icons.water_drop_outlined, c),
              _ambienceChip(p, 'brown', 'Brown', Icons.graphic_eq_rounded, c),
              _ambienceChip(p, 'white', 'White', Icons.air_rounded, c),
              _ambienceChip(p, 'cafe', 'Cafe', Icons.local_cafe_outlined, c),
            ],
          ),
        ],
      ),
    );

    final companionCard = DeskCompanionCard(conn: c, palette: p);

    final leftCards = <Widget>[
      if (c.showTelemetryCard) telemetryCard,
      if (c.showSlidersCard) slidersCard,
      if (c.showControlsCard) togglesCard,
    ];
    final rightCards = <Widget>[
      if (c.showMediaCard) mediaCard,
      if (c.showCompanionCard) companionCard,
    ];
    final allCards = <Widget>[
      if (c.showTelemetryCard) telemetryCard,
      if (c.showSlidersCard) slidersCard,
      if (c.showMediaCard) mediaCard,
      if (c.showControlsCard) togglesCard,
      if (c.showCompanionCard) companionCard,
    ];

    List<Widget> spaced(List<Widget> items) {
      final out = <Widget>[];
      for (var i = 0; i < items.length; i++) {
        if (i > 0) out.add(const SizedBox(height: 12));
        out.add(CascadeReveal(index: i, reduceMotion: c.reduceMotion, child: items[i]));
      }
      return out;
    }

    if (allCards.isEmpty) {
      return Center(
        child: Text(
          'All Home Deck cards are hidden. Enable them in Settings.',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.all(widget.isCompact ? 10 : 16),
      child: widget.isWide && leftCards.isNotEmpty && rightCards.isNotEmpty
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Column(children: spaced(leftCards))),
                const SizedBox(width: 12),
                Expanded(child: Column(children: spaced(rightCards))),
              ],
            )
          : Column(children: spaced(allCards)),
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
            Icon(icon, size: 16, color: p.accent),
            const SizedBox(width: 7),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
            const Spacer(),
            OdometerNumber(
              value: value,
              suffix: '%',
              reduceMotion: widget.conn.reduceMotion,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.accent),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LiquidSliderPill(
          value: value,
          accent: p.accent,
          trackColor: p.subtleBg,
          borderColor: p.border,
          reduceMotion: widget.conn.reduceMotion,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }

  Widget _toggleTile(DeckPalette p, IconData icon, String label, bool active, VoidCallback onTap) {
    return MagneticPress(
      reduceMotion: widget.conn.reduceMotion,
      onTap: () {
        widget.conn.triggerHaptic();
        onTap();
      },
      child: AnimatedContainer(
        duration: widget.conn.reduceMotion ? Duration.zero : DeckMotion.springFast,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.accentSoft : p.subtleBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? p.accent : p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? p.accent : p.textMuted),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _ambienceChip(DeckPalette p, String id, String label, IconData icon, DeckConnectionService c) {
    final active = c.activeAmbience == id;
    return _toggleTile(p, icon, label, active, () => c.toggleAmbience(id));
  }
}
