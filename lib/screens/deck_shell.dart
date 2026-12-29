import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';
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

class _DeckShellState extends State<DeckShell> {
  int _activeTab = 0;
  Offset? _themeWipeOrigin;
  final MotionToastController _toastCtrl = MotionToastController();

  @override
  void initState() {
    super.initState();
    widget.conn.onDevicePinged = _showPingBanner;
    widget.conn.addListener(_syncWakelock);
    _syncWakelock();
  }

  @override
  void dispose() {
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

        return Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              ThemeWipeOverlay(
                themeKey: widget.conn.themeId,
                origin: _themeWipeOrigin,
                flashColor: palette.accent,
                reduceMotion: widget.conn.reduceMotion,
                child: AnimatedContainer(
              duration: widget.conn.reduceMotion ? Duration.zero : DeckMotion.springStandard,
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
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 840;
                    final isCompact = widget.conn.compactMiniMode || constraints.maxWidth < 460;

                    return Column(
                      children: [
                        MacWindowTopBar(
                          palette: palette,
                          conn: widget.conn,
                          activeTab: _activeTab,
                          isWide: isWide,
                          onTabChanged: (i) {
                            widget.conn.triggerHaptic();
                            setState(() => _activeTab = i);
                          },
                          onClosePressed: () {
                            widget.conn.disconnect();
                            _openPairingSheet(palette);
                          },
                          onMiniPressed: widget.conn.toggleCompactMini,
                          onFullscreenPressed: _toggleFullscreen,
                          onOpenPairing: () => _openPairingSheet(palette),
                          onCycleTheme: _cycleTheme,
                        ),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
                            switchInCurve: MotionCurves.snappy,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, anim) {
                              if (widget.conn.reduceMotion) return child;
                              final slide = Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(anim);
                              return FadeTransition(
                                opacity: anim,
                                child: SlideTransition(position: slide, child: child),
                              );
                            },
                            child: _buildActivePage(palette, isWide: isWide, isCompact: isCompact),
                          ),
                        ),
                        if (!isWide)
                          AdaptiveBottomNav(
                            palette: palette,
                            activeTab: _activeTab,
                            reduceMotion: widget.conn.reduceMotion,
                            onTabChanged: (i) {
                              widget.conn.triggerHaptic();
                              setState(() => _activeTab = i);
                            },
                          ),
                      ],
                    );
                  },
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
            reduceMotion: widget.conn.reduceMotion,
          ),
        ],
      ),
    );
      },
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
