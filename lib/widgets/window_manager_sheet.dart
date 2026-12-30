import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';

/// Live Windows 11 Window Manager & App Switcher bottom sheet for eNY Deck.
class WindowManagerSheet extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const WindowManagerSheet({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<WindowManagerSheet> createState() => _WindowManagerSheetState();
}

class _WindowManagerSheetState extends State<WindowManagerSheet> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    await widget.conn.refreshOpenWindows(includeMinimized: true);
    if (mounted) setState(() => _loading = false);
  }

  void _runAction(int hwnd, String action, {bool heavy = false}) {
    widget.conn.triggerHaptic(heavy: heavy);
    widget.conn.sendWindowAction(hwnd, action);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return AnimatedBuilder(
      animation: widget.conn,
      builder: (context, _) {
        final wins = widget.conn.openWindows;
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.78,
          ),
          decoration: BoxDecoration(
            color: p.surfaceSolid,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: p.border),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.textMuted.withOpacity(0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                  child: Row(
                    children: [
                      Icon(Icons.apps_rounded, size: 18, color: p.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'LAPTOP WINDOWS (${wins.length})',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh windows',
                        icon: Icon(Icons.refresh_rounded, size: 18, color: p.textMuted),
                        onPressed: _refresh,
                      ),
                    ],
                  ),
                ),
                // Quick Snap & Show Desktop Bar (applies to active laptop window)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      _quickChip(p, Icons.desktop_windows_outlined, 'Desktop', () => _runAction(0, 'show_desktop')),
                      const SizedBox(width: 6),
                      _quickChip(p, Icons.align_horizontal_left_rounded, 'Snap L', () => _runAction(0, 'snap_left')),
                      const SizedBox(width: 6),
                      _quickChip(p, Icons.crop_free_rounded, 'Center', () => _runAction(0, 'snap_center')),
                      const SizedBox(width: 6),
                      _quickChip(p, Icons.align_horizontal_right_rounded, 'Snap R', () => _runAction(0, 'snap_right')),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.border),
                if (_loading && wins.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(28),
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: p.accent),
                    ),
                  )
                else if (wins.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'No open desktop windows found.',
                      style: TextStyle(color: p.textMuted, fontSize: 13),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                      itemCount: wins.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final w = wins[idx];
                        final hwnd = (w['hwnd'] as num?)?.toInt() ?? 0;
                        final title = (w['title'] ?? 'Window').toString();
                        final proc = (w['process'] ?? '').toString().replaceAll('.exe', '');
                        final active = w['active'] == true;
                        final minimized = w['minimized'] == true;
                        final maximized = w['maximized'] == true;

                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _runAction(hwnd, 'focus'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: active ? p.accent.withOpacity(0.14) : p.cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active ? p.accent.withOpacity(0.55) : p.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: active
                                        ? p.good
                                        : minimized
                                            ? p.textMuted.withOpacity(0.35)
                                            : p.accent.withOpacity(0.6),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                                          color: minimized ? p.textMuted : p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        [
                                          if (proc.isNotEmpty) proc,
                                          if (active) 'Active',
                                          if (minimized) 'Minimized',
                                          if (maximized && !minimized) 'Maximized',
                                        ].join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 10.5, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                _miniAction(p, Icons.align_horizontal_left_rounded, 'Snap Left', () => _runAction(hwnd, 'snap_left')),
                                _miniAction(p, Icons.align_horizontal_right_rounded, 'Snap Right', () => _runAction(hwnd, 'snap_right')),
                                _miniAction(
                                  p,
                                  maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
                                  maximized ? 'Restore' : 'Maximize',
                                  () => _runAction(hwnd, 'maximize'),
                                ),
                                _miniAction(p, Icons.minimize_rounded, 'Minimize', () => _runAction(hwnd, 'minimize')),
                                _miniAction(
                                  p,
                                  Icons.close_rounded,
                                  'Close Window',
                                  () => _runAction(hwnd, 'close', heavy: true),
                                  danger: true,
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
      },
    );
  }

  Widget _quickChip(DeckPalette p, IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: p.cardBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: p.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13.5, color: p.accent),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniAction(DeckPalette p, IconData icon, String tooltip, VoidCallback onTap, {bool danger = false}) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            size: 16,
            color: danger ? p.danger : p.textMuted,
          ),
        ),
      ),
    );
  }
}
