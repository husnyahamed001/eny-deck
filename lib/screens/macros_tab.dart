import 'package:flutter/material.dart';

import '../models/macro_models.dart';
import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/macro_editor_sheet.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';

class MacrosTabView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final bool isWide;
  final bool isCompact;

  const MacrosTabView({
    super.key,
    required this.conn,
    required this.palette,
    required this.isWide,
    required this.isCompact,
  });

  @override
  State<MacrosTabView> createState() => _MacrosTabViewState();
}

class _MacrosTabViewState extends State<MacrosTabView> {
  final PageController _pageCtrl = PageController();
  String? _manualProfileId;
  String? _lastProfileId;
  int _activePageIdx = 0;
  bool _editMode = false;
  String? _flashingTileId;

  @override
  void initState() {
    super.initState();
    widget.conn.syncMacrosFromHost();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _jumpToPageSafe(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageCtrl.hasClients) {
        _pageCtrl.jumpToPage(index);
      }
    });
  }

  MacroProfile _resolveActiveProfile(MacroWorkspace ws, String activeProc) {
    if (ws.profiles.isEmpty) {
      return MacroWorkspace.defaultWorkspace().profiles.first;
    }
    if (ws.autoSwitch && activeProc.isNotEmpty) {
      for (final prof in ws.profiles) {
        if (prof.matchesProcess(activeProc)) return prof;
      }
    }
    if (_manualProfileId != null) {
      return ws.profiles.firstWhere((p) => p.id == _manualProfileId, orElse: () => ws.profiles.first);
    }
    return ws.profiles.first;
  }

  void _triggerTile(MacroTile tile, List<MacroStep> steps, String gestureLabel) {
    if (steps.isEmpty) return;
    widget.conn.triggerHaptic(heavy: true);
    setState(() => _flashingTileId = tile.id);
    widget.conn.runMacroSteps(steps);
    Future.delayed(const Duration(milliseconds: 260), () {
      if (mounted && _flashingTileId == tile.id) {
        setState(() => _flashingTileId = null);
      }
    });
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${tile.label} ($gestureLabel) sent'),
        duration: const Duration(milliseconds: 1100),
      ),
    );
  }

  void _openEditor(MacroProfile profile, MacroPage page, MacroTile? existing) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MacroEditorSheet(
        palette: widget.palette,
        initialTile: existing,
        reduceMotion: widget.conn.reduceMotion,
        onHaptic: () => widget.conn.triggerHaptic(),
        onSave: (updated) {
          final ws = widget.conn.macros;
          final nextProfiles = ws.profiles.map((pr) {
            if (pr.id != profile.id) return pr;
            final nextPages = pr.pages.map((pg) {
              if (pg.id != page.id) return pg;
              final list = List<MacroTile>.from(pg.tiles);
              final idx = list.indexWhere((t) => t.id == updated.id);
              if (idx >= 0) {
                list[idx] = updated;
              } else {
                list.add(updated);
              }
              return pg.copyWith(tiles: list);
            }).toList();
            return pr.copyWith(pages: nextPages);
          }).toList();
          widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
        },
        onDelete: existing == null
            ? null
            : () {
                final ws = widget.conn.macros;
                final nextProfiles = ws.profiles.map((pr) {
                  if (pr.id != profile.id) return pr;
                  final nextPages = pr.pages.map((pg) {
                    if (pg.id != page.id) return pg;
                    return pg.copyWith(tiles: pg.tiles.where((t) => t.id != existing.id).toList());
                  }).toList();
                  return pr.copyWith(pages: nextPages);
                }).toList();
                widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
              },
      ),
    );
  }

  void _addFolderPage(MacroProfile profile) {
    final ws = widget.conn.macros;
    int newIdx = 0;
    final nextProfiles = ws.profiles.map((pr) {
      if (pr.id != profile.id) return pr;
      final pages = List<MacroPage>.from(pr.pages);
      pages.add(
        MacroPage(
          id: 'page-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
          name: 'Folder ${pages.length + 1}',
          tiles: const [],
        ),
      );
      newIdx = pages.length - 1;
      return pr.copyWith(pages: pages);
    }).toList();
    widget.conn.triggerHaptic();
    widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
    setState(() => _activePageIdx = newIdx);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageCtrl.hasClients) {
        _pageCtrl.animateToPage(
          newIdx,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _renameFolderPage(MacroProfile profile, MacroPage page) async {
    final ctrl = TextEditingController(text: page.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.palette.surfaceSolid,
        title: Text('Rename Folder', style: TextStyle(color: widget.palette.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: widget.palette.textPrimary),
          decoration: InputDecoration(
            hintText: 'Folder name',
            hintStyle: TextStyle(color: widget.palette.textMuted),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (nextName == null || nextName.isEmpty || nextName == page.name) return;
    final ws = widget.conn.macros;
    final nextProfiles = ws.profiles.map((pr) {
      if (pr.id != profile.id) return pr;
      final nextPages = pr.pages.map((pg) => pg.id == page.id ? pg.copyWith(name: nextName) : pg).toList();
      return pr.copyWith(pages: nextPages);
    }).toList();
    widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
  }

  void _deleteFolderPage(MacroProfile profile, MacroPage page) {
    if (profile.pages.length <= 1) return;
    final ws = widget.conn.macros;
    int nextSafeIdx = 0;
    final nextProfiles = ws.profiles.map((pr) {
      if (pr.id != profile.id) return pr;
      final remaining = pr.pages.where((pg) => pg.id != page.id).toList();
      nextSafeIdx = _activePageIdx.clamp(0, remaining.length - 1);
      return pr.copyWith(pages: remaining);
    }).toList();
    widget.conn.triggerHaptic(heavy: true);
    widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
    setState(() => _activePageIdx = nextSafeIdx);
    _jumpToPageSafe(nextSafeIdx);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conn;
    final p = widget.palette;
    final ws = c.macros;
    final activeProc = c.snapshot.activeWindowProcess;
    final activeProfile = _resolveActiveProfile(ws, activeProc);
    if (_lastProfileId != null && _lastProfileId != activeProfile.id) {
      _activePageIdx = 0;
      _jumpToPageSafe(0);
    }
    _lastProfileId = activeProfile.id;
    final pages = activeProfile.pages.isNotEmpty
        ? activeProfile.pages
        : [const MacroPage(id: 'page-empty', name: 'Folder 1')];
    final safePageIdx = _activePageIdx.clamp(0, pages.length - 1);
    final currentPage = pages[safePageIdx];
    final cols = widget.isCompact ? 2 : (widget.isWide ? ws.cols.clamp(3, 6) : ws.cols.clamp(2, 4));

    return Padding(
      padding: EdgeInsets.all(widget.isCompact ? 10 : 14),
      child: Column(
        children: [
          GlassCard(
            palette: p,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _autoSwitchPill(p, ws, activeProfile, activeProc),
                      const SizedBox(width: 8),
                      ...ws.profiles.map((prof) {
                        final selected = prof.id == activeProfile.id;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(prof.name),
                            avatar: Icon(macroIconFor(prof.icon), size: 15, color: selected ? p.accent : p.textMuted),
                            selected: selected,
                            selectedColor: p.accentSoft,
                            onSelected: (_) {
                              c.triggerHaptic();
                              setState(() {
                                _manualProfileId = prof.id;
                                _activePageIdx = 0;
                              });
                              _jumpToPageSafe(0);
                              if (ws.autoSwitch) {
                                c.updateMacros(ws.copyWith(autoSwitch: false));
                              }
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Flexible(
                      child: InkWell(
                        onTap: () => _renameFolderPage(activeProfile, currentPage),
                        borderRadius: BorderRadius.circular(6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'FOLDER: ${currentPage.name.toUpperCase()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: p.textMuted),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.edit_outlined, size: 12, color: p.textMuted),
                          ],
                        ),
                      ),
                    ),
                    if (pages.length > 1) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Hold to delete folder',
                        child: HoldToConfirmButton(
                          fillColor: p.danger,
                          borderRadius: BorderRadius.circular(8),
                          reduceMotion: c.reduceMotion,
                          onConfirmed: () => _deleteFolderPage(activeProfile, currentPage),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.danger.withValues(alpha: 0.4)),
                            ),
                            child: Icon(Icons.delete_outline_rounded, size: 14, color: p.danger),
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    DropdownButton<int>(
                      value: ws.cols.clamp(2, 6),
                      underline: const SizedBox.shrink(),
                      isDense: true,
                      dropdownColor: p.surfaceSolid,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary),
                      items: const [
                        DropdownMenuItem(value: 2, child: Text('2 Cols')),
                        DropdownMenuItem(value: 3, child: Text('3 Cols')),
                        DropdownMenuItem(value: 4, child: Text('4 Cols')),
                        DropdownMenuItem(value: 5, child: Text('5 Cols')),
                        DropdownMenuItem(value: 6, child: Text('6 Cols')),
                      ],
                      onChanged: (v) {
                        if (v != null) c.updateMacros(ws.copyWith(cols: v));
                      },
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _editMode = !_editMode),
                      icon: Icon(_editMode ? Icons.check_rounded : Icons.edit_outlined, size: 14),
                      label: Text(_editMode ? 'Done' : 'Edit'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: _editMode ? p.accent : p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: () => _openEditor(activeProfile, currentPage, null),
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label: const Text('Add'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: p.accent,
                        foregroundColor: Colors.black,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: pages.length,
              onPageChanged: (idx) => setState(() => _activePageIdx = idx),
              itemBuilder: (context, pageIdx) {
                final page = pages[pageIdx];
                final pageBody = page.tiles.isEmpty
                    ? Center(
                        child: GlassCard(
                          palette: p,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.grid_view_rounded, size: 32, color: p.accent),
                              const SizedBox(height: 8),
                              Text('Empty Macro Folder', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.textPrimary)),
                              const SizedBox(height: 6),
                              FilledButton.icon(
                                onPressed: () => _openEditor(activeProfile, page, null),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('Create First Macro'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.only(bottom: 8),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: widget.isWide ? 1.25 : 1.05,
                        ),
                        itemCount: page.tiles.length,
                        itemBuilder: (context, idx) {
                          final tile = page.tiles[idx];
                          return _buildMacroTile(p, activeProfile, page, tile, idx);
                        },
                      );
                if (c.reduceMotion) return pageBody;
                return AnimatedBuilder(
                  animation: _pageCtrl,
                  builder: (context, child) {
                    double dist = 0.0;
                    if (_pageCtrl.hasClients && _pageCtrl.position.haveDimensions) {
                      dist = ((_pageCtrl.page ?? safePageIdx.toDouble()) - pageIdx).abs().clamp(0.0, 1.0);
                    }
                    final scale = 1.0 - (dist * 0.07);
                    final opacity = 1.0 - (dist * 0.28);
                    return Opacity(
                      opacity: opacity,
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: pageBody,
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ...List.generate(pages.length, (i) {
                final active = i == safePageIdx;
                return AnimatedContainer(
                  duration: DeckMotion.springFast,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 20 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: active ? p.accent : p.textMuted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                );
              }),
              const SizedBox(width: 10),
              InkWell(
                onTap: () => _addFolderPage(activeProfile),
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: p.subtleBg,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 13, color: p.accent),
                      const SizedBox(width: 3),
                      Text('Folder', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: p.textMuted)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _autoSwitchPill(DeckPalette p, MacroWorkspace ws, MacroProfile active, String proc) {
    final autoOn = ws.autoSwitch;
    final label = autoOn
        ? (proc.isNotEmpty ? 'Auto: ${active.name} ($proc)' : 'Auto-Switch ON')
        : 'Auto-Switch OFF';
    return InkWell(
      onTap: () {
        widget.conn.triggerHaptic();
        widget.conn.updateMacros(ws.copyWith(autoSwitch: !autoOn));
      },
      borderRadius: BorderRadius.circular(99),
      child: AnimatedContainer(
        duration: DeckMotion.springFast,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: autoOn ? p.accentSoft : p.subtleBg,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: autoOn ? p.accent : p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(autoOn ? Icons.auto_awesome_rounded : Icons.lock_outline_rounded, size: 14, color: autoOn ? p.accent : p.textMuted),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: autoOn ? p.accent : p.textMuted)),
          ],
        ),
      ),
    );
  }

  void _reorderTile(MacroProfile profile, MacroPage page, int fromIdx, int toIdx) {
    if (fromIdx == toIdx || fromIdx < 0 || toIdx < 0 || fromIdx >= page.tiles.length || toIdx >= page.tiles.length) return;
    final ws = widget.conn.macros;
    final nextProfiles = ws.profiles.map((pr) {
      if (pr.id != profile.id) return pr;
      final nextPages = pr.pages.map((pg) {
        if (pg.id != page.id) return pg;
        final list = List<MacroTile>.from(pg.tiles);
        final moved = list.removeAt(fromIdx);
        list.insert(toIdx, moved);
        return pg.copyWith(tiles: list);
      }).toList();
      return pr.copyWith(pages: nextPages);
    }).toList();
    widget.conn.triggerHaptic();
    widget.conn.updateMacros(ws.copyWith(profiles: nextProfiles));
  }

  Widget _buildMacroTile(DeckPalette p, MacroProfile profile, MacroPage page, MacroTile tile, int tileIdx) {
    final accent = macroColorFromHex(tile.color, p.accent);
    final flashing = _flashingTileId == tile.id;
    final rm = widget.conn.reduceMotion;

    final tileCard = AnimatedScale(
      scale: flashing ? 0.94 : 1.0,
      duration: rm ? Duration.zero : const Duration(milliseconds: 140),
      child: AnimatedContainer(
        duration: rm ? Duration.zero : DeckMotion.springFast,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: flashing ? accent.withValues(alpha: 0.25) : p.surfaceGlass,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: flashing || _editMode ? accent : p.border, width: flashing ? 1.6 : 1),
        ),
        child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (tile.tap.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('${tile.tap.length}x', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent)),
                    )
                  else
                    const SizedBox(width: 16),
                  if (_editMode)
                    Icon(Icons.edit_rounded, size: 13, color: accent)
                  else
                    const SizedBox(width: 13),
                ],
              ),
              const Spacer(),
              Icon(macroIconFor(tile.icon), size: widget.isCompact ? 24 : 30, color: accent),
              const SizedBox(height: 8),
              Text(
                tile.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _gestureDot(p, accent, 'Tap', tile.tap.isNotEmpty),
                  if (tile.doubleTap.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _gestureDot(p, accent, '2x', true),
                  ],
                  if (tile.longPress.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _gestureDot(p, accent, 'Hold', true),
                  ],
                ],
              ),
            ],
          ),
        ),
      );

    final interactiveTile = MagneticPress(
      reduceMotion: rm,
      child: GestureDetector(
        onTap: () {
          if (_editMode) {
            _openEditor(profile, page, tile);
          } else {
            _triggerTile(tile, tile.tap, 'Tap');
          }
        },
        onDoubleTap: _editMode || tile.doubleTap.isEmpty
            ? null
            : () => _triggerTile(tile, tile.doubleTap, 'Double-Tap'),
        onLongPress: _editMode
            ? null
            : (tile.longPress.isNotEmpty
                ? () => _triggerTile(tile, tile.longPress, 'Hold')
                : () => _openEditor(profile, page, tile)),
        child: tileCard,
      ),
    );

    if (!_editMode) {
      return CascadeReveal(index: tileIdx, reduceMotion: rm, child: interactiveTile);
    }

    return DragTarget<int>(
      onAcceptWithDetails: (details) => _reorderTile(profile, page, details.data, tileIdx),
      builder: (context, candidateData, rejectedData) {
        final hovering = candidateData.isNotEmpty;
        return LongPressDraggable<int>(
          data: tileIdx,
          delay: const Duration(milliseconds: 180),
          feedback: Material(
            color: Colors.transparent,
            child: Transform.rotate(
              angle: rm ? 0.0 : 0.045,
              child: Transform.scale(
                scale: rm ? 1.0 : 1.06,
                child: SizedBox(
                  width: 132,
                  height: 112,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 10)),
                      ],
                    ),
                    child: tileCard,
                  ),
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.28, child: tileCard),
          child: AnimatedScale(
            scale: hovering && !rm ? 1.04 : 1.0,
            duration: rm ? Duration.zero : const Duration(milliseconds: 180),
            curve: MotionCurves.spring,
            child: interactiveTile,
          ),
        );
      },
    );
  }

  Widget _gestureDot(DeckPalette p, Color accent, String label, bool active) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 4.5,
          height: 4.5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? accent : p.textMuted.withValues(alpha: 0.3),
          ),
        ),
        const SizedBox(width: 3),
        Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: p.textMuted)),
      ],
    );
  }
}
