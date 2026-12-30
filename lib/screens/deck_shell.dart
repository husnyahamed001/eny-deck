import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';
import '../widgets/tablet_cockpit_rail.dart';
import 'audio_tab.dart';
import 'deck_tab.dart';
import 'macros_tab.dart';
import 'pairing_sheet.dart';
import 'pocket_tab.dart';
import 'screen_tab.dart';

class DeckShell extends StatefulWidget {
  final DeckConnectionService conn;

  const DeckShell({super.key, required this.conn});

  @override
  State<DeckShell> createState() => _DeckShellState();
}

class _DeckShellState extends State<DeckShell> with WidgetsBindingObserver {
  int _activeTab = 0;
  Offset? _themeWipeOrigin;
  bool _islandExpanded = false;
  bool _drawerOpen = false;
  bool _showCockpitRail = true;
  double? _islandVol;
  double? _islandBright;
  final MotionToastController _toastCtrl = MotionToastController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.conn.onDevicePinged = _showPingBanner;
    widget.conn.addListener(_syncWakelock);
    _syncWakelock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.conn.onAppResumed();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      widget.conn.onAppPaused();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.conn.removeListener(_syncWakelock);
    _toastCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncWakelock() async {
    try {
      if (widget.conn.fullscreenMode || widget.conn.keepScreenAwake) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }

  void _showPingBanner() {
    if (!mounted) return;
    widget.conn.triggerHaptic(heavy: true);
    _toastCtrl.show(
      'Find My Device Ping received from laptop',
      icon: Icons.radar_rounded,
      duration: const Duration(seconds: 3),
    );
  }

  Future<void> _toggleFullscreen() async {
    final next = !widget.conn.fullscreenMode;
    widget.conn.setFullscreen(next);
    if (next) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    await _syncWakelock();
  }

  void _cycleTheme(Offset? origin) {
    setState(() => _themeWipeOrigin = origin);
    const all = DeckThemeId.values;
    final idx = (all.indexOf(widget.conn.themeId) + 1) % all.length;
    final nextTheme = all[idx];
    widget.conn.triggerHaptic();
    widget.conn.setTheme(nextTheme);
    _toastCtrl.show('Theme: ${nextTheme.label}', icon: Icons.contrast_rounded);
  }

  void _openPairingSheet(DeckPalette palette) {
    setState(() {
      _drawerOpen = false;
      _islandExpanded = false;
    });
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PairingAndSettingsSheet(conn: widget.conn, palette: palette),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.conn,
      builder: (context, _) {
        final palette = DeckPalette.of(widget.conn.themeId);
        final reduce = widget.conn.reduceMotion;
        final drawerDur = reduce ? Duration.zero : const Duration(milliseconds: 300);

        return Scaffold(
          backgroundColor: palette.bgGradient.first,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Layout 3b: Right-side Quick Settings & Profiles Push Drawer (sits behind scaled stage)
              if (_drawerOpen)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [palette.windowBg, palette.bgGradient.last],
                      ),
                    ),
                    child: SafeArea(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _buildPushDrawer(palette),
                      ),
                    ),
                  ),
                ),

              // Main Workspace Stage (scales to 0.92 & translates left when Push Drawer opens)
              AnimatedContainer(
                duration: drawerDur,
                curve: MotionCurves.snappy,
                transformAlignment: Alignment.center,
                transform: _drawerOpen
                    ? (Matrix4.identity()
                      ..translate(-264.0, 0.0, 0.0)
                      ..scale(0.92, 0.92, 1.0))
                    : Matrix4.identity(),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_drawerOpen ? 26 : 0),
                  child: GestureDetector(
                    behavior: _drawerOpen ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
                    onTap: _drawerOpen ? () => setState(() => _drawerOpen = false) : null,
                    child: AbsorbPointer(
                      absorbing: _drawerOpen,
                      child: ThemeWipeOverlay(
                        themeKey: widget.conn.themeId,
                        origin: _themeWipeOrigin,
                        flashColor: palette.accent,
                        reduceMotion: reduce,
                        child: AnimatedContainer(
                          duration: reduce ? Duration.zero : DeckMotion.springStandard,
                          curve: DeckMotion.smoothCurve,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: palette.bgGradient,
                            ),
                          ),
                          child: SafeArea(
                            top: !widget.conn.fullscreenMode,
                            bottom: !widget.conn.fullscreenMode,
                            left: !(widget.conn.fullscreenMode && _activeTab == 2),
                            right: !(widget.conn.fullscreenMode && _activeTab == 2),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final isWide = constraints.maxWidth >= 840;
                                final isCompact = widget.conn.compactMiniMode || constraints.maxWidth < 460;
                                final hideChrome = widget.conn.fullscreenMode && _activeTab == 2;
                                // Show Tablet Command Cockpit rail on wide screens when enabled (and not duplicating Deck tab)
                                final cockpitVisible = isWide && !hideChrome && _showCockpitRail && _activeTab != 0;

                                return Stack(
                                  children: [
                                    Column(
                                      children: [
                                        if (!hideChrome)
                                          MacWindowTopBar(
                                            palette: palette,
                                            conn: widget.conn,
                                            activeTab: _activeTab,
                                            isWide: isWide,
                                            islandExpanded: _islandExpanded,
                                            showCockpit: _showCockpitRail,
                                            onTabChanged: (i) {
                                              widget.conn.triggerHaptic();
                                              setState(() {
                                                _activeTab = i;
                                                _islandExpanded = false;
                                              });
                                            },
                                            onClosePressed: () {
                                              widget.conn.disconnect();
                                              _openPairingSheet(palette);
                                            },
                                            onMiniPressed: widget.conn.toggleCompactMini,
                                            onFullscreenPressed: _toggleFullscreen,
                                            onToggleIsland: () {
                                              widget.conn.triggerHaptic();
                                              setState(() => _islandExpanded = !_islandExpanded);
                                            },
                                            onToggleCockpit: () {
                                              widget.conn.triggerHaptic();
                                              setState(() => _showCockpitRail = !_showCockpitRail);
                                            },
                                            onOpenDrawer: () {
                                              widget.conn.triggerHaptic();
                                              setState(() {
                                                _islandExpanded = false;
                                                _drawerOpen = !_drawerOpen;
                                              });
                                            },
                                            onOpenPairing: () => _openPairingSheet(palette),
                                            onCycleTheme: _cycleTheme,
                                          ),
                                        Expanded(
                                          child: Row(
                                            children: [
                                              if (cockpitVisible)
                                                TabletCockpitRail(
                                                  conn: widget.conn,
                                                  palette: palette,
                                                  onCollapse: () {
                                                    widget.conn.triggerHaptic();
                                                    setState(() => _showCockpitRail = false);
                                                  },
                                                ),
                                              Expanded(
                                                child: AnimatedSwitcher(
                                                  duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
                                                  switchInCurve: MotionCurves.snappy,
                                                  switchOutCurve: Curves.easeIn,
                                                  transitionBuilder: (child, anim) {
                                                    if (reduce) return child;
                                                    final slide = Tween<Offset>(
                                                      begin: const Offset(0, 0.02),
                                                      end: Offset.zero,
                                                    ).animate(anim);
                                                    return FadeTransition(
                                                      opacity: anim,
                                                      child: SlideTransition(position: slide, child: child),
                                                    );
                                                  },
                                                  child: _buildActivePage(
                                                    palette,
                                                    isWide: isWide && !cockpitVisible,
                                                    isCompact: isCompact,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (!isWide && !hideChrome)
                                          AdaptiveBottomNav(
                                            palette: palette,
                                            activeTab: _activeTab,
                                            reduceMotion: reduce,
                                            onTabChanged: (i) {
                                              widget.conn.triggerHaptic();
                                              setState(() {
                                                _activeTab = i;
                                                _islandExpanded = false;
                                              });
                                            },
                                          ),
                                      ],
                                    ),

                                    // Layout 3a: Interactive Dynamic Island Quick Controls Dropdown
                                    if (_islandExpanded && !hideChrome) ...[
                                      Positioned.fill(
                                        top: 54,
                                        child: GestureDetector(
                                          onTap: () => setState(() => _islandExpanded = false),
                                          child: Container(color: Colors.black.withValues(alpha: 0.18)),
                                        ),
                                      ),
                                      Positioned(
                                        top: 62,
                                        left: 14,
                                        right: isWide ? null : 14,
                                        child: _buildDynamicIslandDropdown(palette, isWide: isWide),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              MotionToastStack(
                controller: _toastCtrl,
                surfaceColor: palette.surfaceSolid,
                borderColor: palette.border,
                textColor: palette.textPrimary,
                defaultAccent: palette.accent,
                reduceMotion: reduce,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDynamicIslandDropdown(DeckPalette p, {required bool isWide}) {
    final snap = widget.conn.snapshot;
    final online = widget.conn.connState == DeckConnState.connected;
    final vol = _islandVol ?? snap.volume.toDouble().clamp(0.0, 100.0);
    final bright = _islandBright ?? snap.brightness.toDouble().clamp(0.0, 100.0);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isWide ? 360 : 440),
      child: GlassCard(
        palette: p,
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.laptop_mac_rounded, size: 17, color: p.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.conn.activeHost?.name ?? 'Not Paired',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textPrimary),
                      ),
                      Text(
                        online
                            ? 'CPU ${snap.cpuPct.round()}%  |  RAM ${snap.ramPct.round()}%  |  BAT ${snap.batteryPct}%'
                            : 'Tap Pair to connect to eNY island',
                        style: TextStyle(
                          fontSize: 11,
                          color: p.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 36,
                  child: OutlinedButton(
                    onPressed: () => _openPairingSheet(p),
                    child: const Text('Hosts'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(snap.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 16, color: p.accent),
                Expanded(
                  child: Slider(
                    value: vol,
                    min: 0,
                    max: 100,
                    activeColor: p.accent,
                    onChanged: (v) {
                      setState(() => _islandVol = v);
                      widget.conn.setVolume(v.round(), live: true);
                    },
                    onChangeEnd: (v) {
                      widget.conn.setVolume(v.round());
                      setState(() => _islandVol = null);
                    },
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${vol.round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Icon(Icons.brightness_6_rounded, size: 16, color: p.accent),
                Expanded(
                  child: Slider(
                    value: bright,
                    min: 0,
                    max: 100,
                    activeColor: p.accent,
                    onChanged: (v) {
                      setState(() => _islandBright = v);
                      widget.conn.setBrightness(v.round(), live: true);
                    },
                    onChangeEnd: (v) {
                      widget.conn.setBrightness(v.round());
                      setState(() => _islandBright = null);
                    },
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${bright.round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _islandChip(
                    p,
                    snap.mediaPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    snap.mediaPlaying ? 'Pause' : 'Play',
                    snap.mediaPlaying,
                    () {
                      widget.conn.triggerHaptic();
                      widget.conn.mediaAction('play_pause');
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _islandChip(
                    p,
                    snap.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    snap.micMuted ? 'Mic Muted' : 'Mic Live',
                    snap.micMuted,
                    () {
                      widget.conn.triggerHaptic();
                      widget.conn.toggleDesktop('mic_mute');
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _islandChip(
                    p,
                    Icons.coffee_rounded,
                    'Awake',
                    snap.awakeActive,
                    () {
                      widget.conn.triggerHaptic();
                      widget.conn.toggleDesktop('awake');
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _islandChip(DeckPalette p, IconData icon, String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: active ? p.accentSoft : p.subtleBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? p.accent.withValues(alpha: 0.65) : p.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: active ? p.accent : p.textMuted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPushDrawer(DeckPalette p) {
    return SizedBox(
      width: 268,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, size: 18, color: p.accent),
                const SizedBox(width: 8),
                Text(
                  'DECK CONTROLS',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textPrimary),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Close Drawer',
                  onPressed: () => setState(() => _drawerOpen = false),
                  icon: Icon(Icons.close_rounded, size: 20, color: p.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('THEME', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: DeckThemeId.values.map((id) {
                final active = id == widget.conn.themeId;
                return InkWell(
                  onTap: () {
                    widget.conn.triggerHaptic();
                    widget.conn.setTheme(id);
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: active ? p.accentSoft : p.subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: active ? p.accent : p.border),
                    ),
                    child: Text(
                      id.label,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text('PREFERENCES', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            const SizedBox(height: 10),
            _drawerSwitch(
              p,
              'Tablet Cockpit Rail',
              _showCockpitRail,
              (v) => setState(() => _showCockpitRail = v),
            ),
            const SizedBox(height: 10),
            _drawerSwitch(
              p,
              'Keep Screen Awake',
              widget.conn.keepScreenAwake,
              (v) => widget.conn.updateAppPrefs(keepAwake: v),
            ),
            const SizedBox(height: 10),
            _drawerSwitch(
              p,
              'Haptic Feedback',
              widget.conn.hapticsEnabled,
              (v) => widget.conn.updateAppPrefs(haptics: v),
            ),
            const SizedBox(height: 10),
            _drawerSwitch(
              p,
              'Reduce Motion',
              widget.conn.reduceMotion,
              (v) => widget.conn.updateAppPrefs(reduceMotion: v),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton.icon(
                onPressed: () => _openPairingSheet(p),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('Pairing, Hosts & Settings'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerSwitch(DeckPalette p, String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
        ),
        SquashToggle(
          value: value,
          activeColor: p.accent,
          inactiveColor: p.border,
          reduceMotion: widget.conn.reduceMotion,
          onChanged: (v) {
            widget.conn.triggerHaptic();
            onChanged(v);
          },
        ),
      ],
    );
  }

  Widget _buildActivePage(DeckPalette p, {required bool isWide, required bool isCompact}) {
    if (_activeTab == 0) {
      return DeckTabView(
        key: const ValueKey('tab-deck'),
        conn: widget.conn,
        palette: p,
        isWide: isWide,
        isCompact: isCompact,
      );
    }
    if (_activeTab == 1) {
      return MacrosTabView(
        key: const ValueKey('tab-macros'),
        conn: widget.conn,
        palette: p,
        isWide: isWide,
        isCompact: isCompact,
      );
    }
    if (_activeTab == 2) {
      return ScreenTabView(
        key: const ValueKey('tab-screen'),
        conn: widget.conn,
        palette: p,
        isWide: isWide,
        isCompact: isCompact,
      );
    }
    if (_activeTab == 3) {
      return AudioMixerTabView(
        key: const ValueKey('tab-audio'),
        conn: widget.conn,
        palette: p,
        isWide: isWide,
      );
    }
    return PocketTabView(
      key: const ValueKey('tab-pocket'),
      conn: widget.conn,
      palette: p,
      isWide: isWide,
      isCompact: isCompact,
    );
  }
}
