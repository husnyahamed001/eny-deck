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
  DeckTabItem('remote', 'Remote & S Pen', Icons.draw_rounded),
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
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClosePressed;
  final VoidCallback onMiniPressed;
  final VoidCallback onFullscreenPressed;
  final VoidCallback onOpenPairing;
  final ValueChanged<Offset?> onCycleTheme;

  const MacWindowTopBar({
    super.key,
    required this.palette,
    required this.conn,
    required this.activeTab,
    required this.isWide,
    required this.onTabChanged,
    required this.onClosePressed,
    required this.onMiniPressed,
    required this.onFullscreenPressed,
    required this.onOpenPairing,
    required this.onCycleTheme,
  });

  @override
  Widget build(BuildContext context) {
    final host = conn.activeHost;
    final online = conn.connState == DeckConnState.connected;
    final statusColor = online
        ? palette.good
        : (conn.connState == DeckConnState.connecting ? palette.warn : palette.danger);

    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: palette.windowBg,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          MacTrafficLights(
            onClose: onClosePressed,
            onMinimize: onMiniPressed,
            onFullscreen: onFullscreenPressed,
            isMini: conn.compactMiniMode,
            isFullscreen: conn.fullscreenMode,
          ),
          const SizedBox(width: 14),
          BreathingIslandPill(
            glowColor: statusColor,
            backgroundColor: palette.subtleBg,
            borderColor: palette.border,
            active: online,
            reduceMotion: conn.reduceMotion,
            onTap: onOpenPairing,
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
                  constraints: BoxConstraints(maxWidth: isWide ? 170 : 105),
                  child: Text(
                    host?.name ?? 'Pair Laptop',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.textPrimary),
                  ),
                ),
                if (online && conn.latencyMs != null && isWide) ...[
                  const SizedBox(width: 6),
                  Text(
                    conn.usbDirect ? 'USB' : '${conn.latencyMs}ms',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: palette.accent),
                  ),
                ],
              ],
            ),
          ),
          if (isWide && conn.hosts.isNotEmpty) ...[
            const SizedBox(width: 10),
            AvatarFanOutStack(
              reduceMotion: conn.reduceMotion,
              items: [
                AvatarFanOutItem(
                  icon: Icons.laptop_mac_rounded,
                  color: online ? palette.good : palette.textMuted,
                  tooltip: host?.name ?? 'Active Host',
                ),
                AvatarFanOutItem(
                  icon: Icons.tablet_mac_rounded,
                  color: palette.accent,
                  tooltip: 'This Deck (${conn.hosts.length} saved host${conn.hosts.length == 1 ? '' : 's'})',
                ),
                if (conn.hosts.length > 1)
                  AvatarFanOutItem(
                    icon: Icons.devices_other_rounded,
                    color: palette.warn,
                    tooltip: '${conn.hosts.length - 1} other host(s)',
                  ),
              ],
            ),
          ],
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
            builder: (btnCtx) => IconButton(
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
          SpringPopoverMenuButton(
            icon: Icons.bolt_rounded,
            iconColor: palette.textPrimary,
            surfaceColor: palette.surfaceSolid,
            borderColor: palette.border,
            textColor: palette.textPrimary,
            tooltip: 'Quick Actions',
            reduceMotion: conn.reduceMotion,
            actions: [
              SpringPopoverAction(
                icon: conn.compactMiniMode ? Icons.open_in_full_rounded : Icons.close_fullscreen_rounded,
                label: conn.compactMiniMode ? 'Exit Compact Mode' : 'Compact Mini Mode',
                onTap: onMiniPressed,
              ),
              SpringPopoverAction(
                icon: conn.fullscreenMode ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                label: conn.fullscreenMode ? 'Exit Fullscreen' : 'Enter Fullscreen',
                onTap: onFullscreenPressed,
              ),
              SpringPopoverAction(
                icon: Icons.contrast_rounded,
                label: 'Cycle Theme',
                color: palette.accent,
                onTap: () => onCycleTheme(null),
              ),
              SpringPopoverAction(
                icon: Icons.tune_rounded,
                label: 'Settings & Pairing',
                color: palette.accent,
                onTap: onOpenPairing,
              ),
            ],
          ),
          IconButton(
            tooltip: 'Settings, Hosts & QR Pairing',
            onPressed: onOpenPairing,
            icon: Icon(Icons.tune_rounded, size: 18, color: palette.accent),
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
    const double itemWidth = 104;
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
                              tab.id == 'remote' ? 'Remote' : tab.label,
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

class AdaptiveBottomNav extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final dur = reduceMotion ? Duration.zero : const Duration(milliseconds: 300);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: GlassCard(
        palette: palette,
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotW = constraints.maxWidth / kDeckTabs.length;
            return SizedBox(
              height: 46,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: dur,
                    curve: MotionCurves.spring,
                    left: activeTab * slotW,
                    top: 0,
                    bottom: 0,
                    width: slotW,
                    child: Container(
                      decoration: BoxDecoration(
                        color: palette.accentSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.accent.withValues(alpha: 0.4)),
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(kDeckTabs.length, (i) {
                      final tab = kDeckTabs[i];
                      final active = i == activeTab;
                      return Expanded(
                        child: InkWell(
                          onTap: () => onTabChanged(i),
                          borderRadius: BorderRadius.circular(14),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(tab.icon, size: 18, color: active ? palette.accent : palette.textMuted),
                              const SizedBox(height: 2),
                              Text(
                                tab.id == 'remote' ? 'Remote' : tab.label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  color: active ? palette.textPrimary : palette.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
