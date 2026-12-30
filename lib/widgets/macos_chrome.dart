import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import 'motion_kit.dart';

class DeckTabItem {
  final String id;
  final String label;
  final IconData icon;
  const DeckTabItem(this.id, this.label, this.icon);
}

const List<DeckTabItem> kDeckTabs = [
  DeckTabItem('deck', 'Deck', Icons.grid_view_rounded),
  DeckTabItem('macros', 'Macros', Icons.apps_rounded),
  DeckTabItem('remote', 'Remote', Icons.draw_rounded),
  DeckTabItem('audio', 'Audio', Icons.graphic_eq_rounded),
  DeckTabItem('pocket', 'Pocket', Icons.inventory_2_outlined),
];

class GlassCard extends StatelessWidget {
  final DeckPalette palette;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const GlassCard({
    super.key,
    required this.palette,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: AnimatedContainer(
          duration: DeckMotion.springFast,
          curve: DeckMotion.smoothCurve,
          padding: padding,
          decoration: BoxDecoration(
            color: palette.cardBg,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: palette.border, width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}

class MacTrafficLights extends StatelessWidget {
  final VoidCallback onClose;
  final VoidCallback onMinimize;
  final VoidCallback onFullscreen;
  final bool isMini;
  final bool isFullscreen;

  const MacTrafficLights({
    super.key,
    required this.onClose,
    required this.onMinimize,
    required this.onFullscreen,
    required this.isMini,
    required this.isFullscreen,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _dot(const Color(0xFFFF5F56), Icons.close_rounded, 'Disconnect / Hosts', onClose),
        const SizedBox(width: 8),
        _dot(const Color(0xFFFFBD2E), isMini ? Icons.open_in_full_rounded : Icons.remove_rounded, 'Compact Mini Mode', onMinimize),
        const SizedBox(width: 8),
        _dot(const Color(0xFF27C93F), isFullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, 'Fullscreen', onFullscreen),
      ],
    );
  }

  Widget _dot(Color color, IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: AnimatedContainer(
          duration: DeckMotion.springFast,
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 6)],
          ),
          child: Icon(icon, size: 9, color: Colors.black.withValues(alpha: 0.65)),
        ),
      ),
    );
  }
}

class MacWindowTopBar extends StatelessWidget {
  final DeckPalette palette;
  final DeckConnectionService conn;
  final int activeTab;
  final bool isWide;
  final bool islandExpanded;
  final bool showCockpit;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClosePressed;
  final VoidCallback onMiniPressed;
  final VoidCallback onFullscreenPressed;
  final VoidCallback onToggleIsland;
  final VoidCallback onToggleCockpit;
  final VoidCallback onOpenDrawer;
  final VoidCallback onOpenPairing;
  final ValueChanged<Offset?> onCycleTheme;

  const MacWindowTopBar({
    super.key,
    required this.palette,
    required this.conn,
    required this.activeTab,
    required this.isWide,
    required this.islandExpanded,
    required this.showCockpit,
    required this.onTabChanged,
    required this.onClosePressed,
    required this.onMiniPressed,
    required this.onFullscreenPressed,
    required this.onToggleIsland,
    required this.onToggleCockpit,
    required this.onOpenDrawer,
    required this.onOpenPairing,
    required this.onCycleTheme,
  });

  @override
  Widget build(BuildContext context) {
    final host = conn.activeHost;
    final online = conn.connState == DeckConnState.connected;
    final snap = conn.snapshot;
    final statusColor = online
        ? palette.good
        : (conn.connState == DeckConnState.connecting ? palette.warn : palette.danger);

    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: palette.windowBg,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          if (isWide) ...[
            MacTrafficLights(
              onClose: onClosePressed,
              onMinimize: onMiniPressed,
              onFullscreen: onFullscreenPressed,
              isMini: conn.compactMiniMode,
              isFullscreen: conn.fullscreenMode,
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: showCockpit ? 'Hide Command Cockpit' : 'Show Command Cockpit',
              child: InkWell(
                onTap: onToggleCockpit,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: showCockpit ? palette.accentSoft : palette.subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: showCockpit ? palette.accent.withValues(alpha: 0.6) : palette.border,
                    ),
                  ),
                  child: Icon(
                    Icons.view_sidebar_rounded,
                    size: 16,
                    color: showCockpit ? palette.accent : palette.textMuted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],

          // Layout 3: Interactive Dynamic Island Status Pill
          BreathingIslandPill(
            glowColor: islandExpanded ? palette.accent : statusColor,
            backgroundColor: islandExpanded ? palette.accentSoft : palette.subtleBg,
            borderColor: islandExpanded ? palette.accent.withValues(alpha: 0.7) : palette.border,
            active: online || islandExpanded,
            reduceMotion: conn.reduceMotion,
            onTap: onToggleIsland,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PulseBeacon(
                  color: statusColor,
                  size: 8,
                  active: online || conn.connState == DeckConnState.connecting,
                  reduceMotion: conn.reduceMotion,
                ),
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isWide ? 145 : 96),
                  child: Text(
                    host?.name ?? 'Pair Laptop',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textPrimary),
                  ),
                ),
                if (online) ...[
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.cardBg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${snap.cpuPct.round()}%  ${snap.batteryPct}%',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: islandExpanded ? 0.5 : 0.0,
                  duration: conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
                  child: Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: palette.textMuted),
                ),
              ],
            ),
          ),

          if (isWide) ...[
            const Spacer(),
            _SegmentedTabBar(
              palette: palette,
              activeTab: activeTab,
              reduceMotion: conn.reduceMotion,
              onTabChanged: onTabChanged,
            ),
            const Spacer(),
          ] else
            const Spacer(),

          Builder(
            builder: (btnCtx) => SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                tooltip: 'Switch Theme (${palette.id.label})',
                onPressed: () {
                  final box = btnCtx.findRenderObject() as RenderBox?;
                  final origin = box != null
                      ? box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2))
                      : null;
                  onCycleTheme(origin);
                },
                icon: Icon(Icons.contrast_rounded, size: 18, color: palette.textPrimary),
              ),
            ),
          ),
          SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
              tooltip: 'Quick Settings & Profiles Drawer',
              onPressed: onOpenDrawer,
              icon: Icon(Icons.tune_rounded, size: 18, color: palette.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedTabBar extends StatelessWidget {
  final DeckPalette palette;
  final int activeTab;
  final bool reduceMotion;
  final ValueChanged<int> onTabChanged;

  const _SegmentedTabBar({
    required this.palette,
    required this.activeTab,
    required this.onTabChanged,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    final dur = reduceMotion ? Duration.zero : const Duration(milliseconds: 300);
    const double itemWidth = 96;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.subtleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: SizedBox(
        width: itemWidth * kDeckTabs.length,
        height: 30,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: dur,
              curve: MotionCurves.spring,
              left: activeTab * itemWidth,
              top: 0,
              bottom: 0,
              width: itemWidth,
              child: Container(
                decoration: BoxDecoration(
                  color: palette.accentSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: palette.accent.withValues(alpha: 0.55)),
                ),
              ),
            ),
            Row(
              children: List.generate(kDeckTabs.length, (i) {
                final tab = kDeckTabs[i];
                final active = i == activeTab;
                return SizedBox(
                  width: itemWidth,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTabChanged(i),
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(tab.icon, size: 14, color: active ? palette.accent : palette.textMuted),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              tab.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active ? palette.textPrimary : palette.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// Layout 1: Floating Liquid Glass Name-Pill Dock (detached frosted pill with spring expansion).
class AdaptiveBottomNav extends StatefulWidget {
  final DeckPalette palette;
  final int activeTab;
  final bool reduceMotion;
  final ValueChanged<int> onTabChanged;

  const AdaptiveBottomNav({
    super.key,
    required this.palette,
    required this.activeTab,
    required this.onTabChanged,
    this.reduceMotion = false,
  });

  @override
  State<AdaptiveBottomNav> createState() => _AdaptiveBottomNavState();
}

class _AdaptiveBottomNavState extends State<AdaptiveBottomNav> {
  int? _pressedIndex;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final dur = widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 300);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            height: 64,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: p.brightness == Brightness.dark ? 0.36 : 0.12),
                  blurRadius: 28,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  decoration: BoxDecoration(
                    color: p.surfaceSolid.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(
                      color: p.brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.08),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(kDeckTabs.length, (i) {
                      final tab = kDeckTabs[i];
                      final active = i == widget.activeTab;
                      final pressed = _pressedIndex == i;

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (_) => setState(() => _pressedIndex = i),
                        onTapUp: (_) {
                          setState(() => _pressedIndex = null);
                          widget.onTabChanged(i);
                        },
                        onTapCancel: () => setState(() => _pressedIndex = null),
                        child: AnimatedScale(
                          scale: (pressed && !widget.reduceMotion) ? 0.92 : 1.0,
                          duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 110),
                          child: AnimatedContainer(
                            duration: dur,
                            curve: MotionCurves.spring,
                            height: 48,
                            padding: EdgeInsets.symmetric(horizontal: active ? 16 : 12),
                            decoration: BoxDecoration(
                              color: active ? p.accentSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: active ? p.accent.withValues(alpha: 0.55) : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedScale(
                                  scale: (active && !widget.reduceMotion) ? 1.08 : 1.0,
                                  duration: dur,
                                  curve: MotionCurves.spring,
                                  child: Icon(
                                    tab.icon,
                                    size: 21,
                                    color: active
                                        ? p.accent
                                        : p.textMuted.withValues(alpha: 0.65),
                                  ),
                                ),
                                AnimatedSize(
                                  duration: dur,
                                  curve: MotionCurves.snappy,
                                  child: active
                                      ? Padding(
                                          padding: const EdgeInsets.only(left: 7),
                                          child: Text(
                                            tab.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.fade,
                                            softWrap: false,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
