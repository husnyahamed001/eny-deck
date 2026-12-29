import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/annotation_canvas.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';
import '../widgets/presenter_view.dart';

enum ScreenMode { liveScreen, trackpad, sPenInk, annotate, presenter }

class ScreenTabView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final bool isWide;
  final bool isCompact;

  const ScreenTabView({
    super.key,
    required this.conn,
    required this.palette,
    required this.isWide,
    required this.isCompact,
  });

  @override
  State<ScreenTabView> createState() => _ScreenTabViewState();
}

class _ScreenTabViewState extends State<ScreenTabView> {
  static const List<Color> _inkPalette = [
    Color(0xFF38BDF8),
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFF22C55E),
    Color(0xFFFFFFFF),
  ];

  ScreenMode _mode = ScreenMode.liveScreen;
  int _selectedHwnd = 0;
  String _selectedLabel = 'Full Screen';
  bool _streaming = true;
  bool _fetchingFrame = false;
  Uint8List? _frameBytes;
  int _fps = 0;
  int _framesThisSec = 0;
  Timer? _frameTimer;
  Timer? _fpsTimer;

  // S Pen telemetry HUD (B1)
  bool _palmRejection = true;
  double _penPressure = 0.0;
  double _penTiltDeg = 0.0;
  bool _penActive = false;

  // Annotation & Laser state (B2)
  AnnotationTool _tool = AnnotationTool.pen;
  Color _inkColor = const Color(0xFF38BDF8);
  final List<InkStroke> _strokes = [];
  InkStroke? _activeStroke;
  Offset? _laserPoint;

  // Trackpad & Soft Keyboard
  bool _dragLock = false;
  bool _showKeyboardBar = false;
  final _kbCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.conn.refreshOpenWindows();
    _startFrameLoop();
  }

  @override
  void dispose() {
    if (_dragLock) {
      widget.conn.sendTrackpadEvent({'action': 'up'});
      _dragLock = false;
    }
    _frameTimer?.cancel();
    _fpsTimer?.cancel();
    _kbCtrl.dispose();
    super.dispose();
  }

  void _startFrameLoop() {
    _frameTimer?.cancel();
    _fpsTimer?.cancel();
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _fps = _framesThisSec;
        _framesThisSec = 0;
      });
    });
    _frameTimer = Timer.periodic(const Duration(milliseconds: 95), (_) => _pullFrame());
  }

  Future<void> _pullFrame() async {
    if (!mounted || !_streaming || _fetchingFrame || _mode == ScreenMode.trackpad || _mode == ScreenMode.presenter) {
      return;
    }
    if (widget.conn.activeHost == null) return;
    _fetchingFrame = true;
    try {
      final bytes = await widget.conn.fetchScreenFrame(hwnd: _selectedHwnd, width: widget.isWide ? 1280 : 960, quality: 65);
      if (mounted && bytes != null && bytes.isNotEmpty) {
        _framesThisSec += 1;
        setState(() => _frameBytes = bytes);
      }
    } finally {
      _fetchingFrame = false;
    }
  }

  void _handlePenPointer(String action, PointerEvent evt, Size boxSize) {
    final isStylus = evt.kind == PointerDeviceKind.stylus || evt.kind == PointerDeviceKind.invertedStylus;
    if (_mode == ScreenMode.sPenInk && _palmRejection && !isStylus && evt.kind == PointerDeviceKind.touch) {
      return;
    }
    if (boxSize.width <= 0 || boxSize.height <= 0) return;

    final nx = (evt.localPosition.dx / boxSize.width).clamp(0.0, 1.0);
    final ny = (evt.localPosition.dy / boxSize.height).clamp(0.0, 1.0);
    final pressure = (evt.pressureMax > evt.pressureMin)
        ? ((evt.pressure - evt.pressureMin) / (evt.pressureMax - evt.pressureMin)).clamp(0.0, 1.0)
        : 0.65;
    final tiltDeg = (evt.tilt * 180.0 / math.pi).clamp(0.0, 90.0);
    final barrel = (evt.buttons & kSecondaryStylusButton) != 0 || (evt.buttons & kSecondaryMouseButton) != 0;

    if (_mode == ScreenMode.annotate) {
      if (_tool == AnnotationTool.laser) {
        setState(() => _laserPoint = action == 'up' ? null : evt.localPosition);
        return;
      }
      if (_tool == AnnotationTool.eraser) {
        if (action == 'down' || action == 'move') {
          setState(() {
            _strokes.removeWhere((s) => s.points.any((pt) => (pt.offset - evt.localPosition).distance < 22));
          });
        }
        return;
      }
      if (action == 'down') {
        setState(() {
          _activeStroke = InkStroke(
            points: [InkPoint(evt.localPosition, pressure)],
            color: _inkColor,
            baseWidth: 3.4,
            isHighlighter: _tool == AnnotationTool.highlighter,
          );
        });
      } else if (action == 'move' && _activeStroke != null) {
        setState(() {
          _activeStroke = InkStroke(
            points: [..._activeStroke!.points, InkPoint(evt.localPosition, pressure)],
            color: _activeStroke!.color,
            baseWidth: _activeStroke!.baseWidth,
            isHighlighter: _activeStroke!.isHighlighter,
          );
        });
      } else if (action == 'up' && _activeStroke != null) {
        setState(() {
          _strokes.add(_activeStroke!);
          _activeStroke = null;
        });
      }
      return;
    }

    // Live Screen or S Pen Ink mode -> forward to laptop
    setState(() {
      _penPressure = pressure;
      _penTiltDeg = tiltDeg;
      _penActive = action != 'up';
    });
    widget.conn.sendSpenEvent(
      action: action,
      x: nx,
      y: ny,
      hwnd: _selectedHwnd,
      pressure: pressure,
      tiltDeg: tiltDeg,
      barrel: barrel,
    );
  }

  void _openWindowPicker(DeckPalette p) {
    widget.conn.refreshOpenWindows();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => AnimatedBuilder(
        animation: widget.conn,
        builder: (context, _) {
          final wins = widget.conn.openWindows;
          return Container(
            decoration: BoxDecoration(
              color: p.surfaceSolid,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border.all(color: p.border),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.window_rounded, color: p.accent, size: 18),
                    const SizedBox(width: 8),
                    Text('Select Screen or Single Window', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textPrimary)),
                    const Spacer(),
                    IconButton(
                      onPressed: widget.conn.refreshOpenWindows,
                      icon: Icon(Icons.refresh_rounded, color: p.accent, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Icon(Icons.desktop_windows_rounded, color: _selectedHwnd == 0 ? p.accent : p.textMuted),
                  title: Text('Full Primary Screen', style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w700)),
                  trailing: _selectedHwnd == 0 ? Icon(Icons.check_rounded, color: p.accent) : null,
                  onTap: () {
                    setState(() {
                      _selectedHwnd = 0;
                      _selectedLabel = 'Full Screen';
                    });
                    Navigator.of(context).pop();
                  },
                ),
                const Divider(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: wins.length,
                    itemBuilder: (context, idx) {
                      final w = wins[idx];
                      final hwnd = (w['hwnd'] is int) ? w['hwnd'] as int : 0;
                      final title = (w['title'] ?? 'Window').toString();
                      final proc = (w['process'] ?? '').toString();
                      final sel = hwnd == _selectedHwnd;
                      return ListTile(
                        dense: true,
                        leading: Icon(Icons.web_asset_rounded, color: sel ? p.accent : p.textMuted),
                        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600)),
                        subtitle: Text(proc, style: TextStyle(fontSize: 11, color: p.textMuted)),
                        trailing: sel ? Icon(Icons.check_rounded, color: p.accent) : null,
                        onTap: () {
                          setState(() {
                            _selectedHwnd = hwnd;
                            _selectedLabel = proc.isNotEmpty ? proc : title;
                          });
                          Navigator.of(context).pop();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;

    return Padding(
      padding: EdgeInsets.all(widget.isCompact ? 8 : 12),
      child: Column(
        children: [
          GlassCard(
            palette: p,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openWindowPicker(p),
                    icon: Icon(_selectedHwnd == 0 ? Icons.desktop_windows_outlined : Icons.web_asset_rounded, size: 15, color: p.accent),
                    label: Text(_selectedLabel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  const SizedBox(width: 10),
                  _modePill(p, ScreenMode.liveScreen, Icons.monitor_rounded, 'Live Screen'),
                  _modePill(p, ScreenMode.trackpad, Icons.touch_app_outlined, 'Trackpad'),
                  _modePill(p, ScreenMode.sPenInk, Icons.edit_rounded, 'S Pen Ink'),
                  _modePill(p, ScreenMode.annotate, Icons.brush_outlined, 'Laser & Draw'),
                  _modePill(p, ScreenMode.presenter, Icons.slideshow_rounded, 'Presenter'),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: p.subtleBg,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: p.border),
                    ),
                    child: OdometerNumber(
                      value: _fps,
                      suffix: ' FPS',
                      reduceMotion: widget.conn.reduceMotion,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.accent),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
              switchInCurve: MotionCurves.snappy,
              child: KeyedSubtree(
                key: ValueKey(_mode),
                child: _mode == ScreenMode.presenter
                    ? PresenterRemoteView(conn: widget.conn, palette: p)
                    : _mode == ScreenMode.trackpad
                        ? _buildTrackpad(p)
                        : _buildLiveCanvas(p),
              ),
            ),
          ),
          if (_showKeyboardBar) ...[
            const SizedBox(height: 8),
            _buildKeyboardBar(p),
          ],
        ],
      ),
    );
  }

  Widget _modePill(DeckPalette p, ScreenMode m, IconData icon, String label) {
    final active = _mode == m;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () {
          widget.conn.triggerHaptic();
          if (_dragLock && m != ScreenMode.trackpad) {
            widget.conn.sendTrackpadEvent({'action': 'up'});
            _dragLock = false;
          }
          setState(() => _mode = m);
        },
        borderRadius: BorderRadius.circular(99),
        child: AnimatedContainer(
          duration: DeckMotion.springFast,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? p.accentSoft : p.subtleBg,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: active ? p.accent : p.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: active ? p.accent : p.textMuted),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: active ? p.accent : p.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveCanvas(DeckPalette p) {
    return Row(
      children: [
        Expanded(
          child: GlassCard(
            palette: p,
            padding: const EdgeInsets.all(6),
            child: LayoutBuilder(
              builder: (context, box) {
                final size = Size(box.maxWidth, box.maxHeight);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: _frameBytes != null
                          ? Image.memory(
                              _frameBytes!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                            )
                          : Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.cast_connected_rounded, size: 36, color: p.accent),
                                  const SizedBox(height: 8),
                                  Text(
                                    widget.conn.activeHost == null
                                        ? 'Connect to your laptop to mirror screen'
                                        : 'Streaming live laptop display...',
                                    style: TextStyle(fontSize: 13, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    Positioned.fill(
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerHover: (e) => _handlePenPointer('hover', e, size),
                        onPointerDown: (e) => _handlePenPointer('down', e, size),
                        onPointerMove: (e) => _handlePenPointer('move', e, size),
                        onPointerUp: (e) => _handlePenPointer('up', e, size),
                        onPointerCancel: (e) => _handlePenPointer('up', e, size),
                        child: CustomPaint(
                          painter: AnnotationOverlayPainter(
                            strokes: _strokes,
                            activeStroke: _activeStroke,
                            laserPoint: _laserPoint,
                          ),
                        ),
                      ),
                    ),
                    if (_mode == ScreenMode.sPenInk)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: _penActive ? p.accent : p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.edit_rounded, size: 13, color: p.accent),
                              const SizedBox(width: 6),
                              Text(
                                'Pressure ${(_penPressure * 100).round()}%  •  Tilt ${_penTiltDeg.round()}°',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        GlassCard(
          palette: p,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _railBtn(p, Icons.edit_rounded, 'Pen', _mode == ScreenMode.annotate && _tool == AnnotationTool.pen, () {
                  setState(() {
                    _mode = ScreenMode.annotate;
                    _tool = AnnotationTool.pen;
                  });
                }),
                _railBtn(p, Icons.border_color_outlined, 'Highlighter', _mode == ScreenMode.annotate && _tool == AnnotationTool.highlighter, () {
                  setState(() {
                    _mode = ScreenMode.annotate;
                    _tool = AnnotationTool.highlighter;
                  });
                }),
                _railBtn(p, Icons.flare_rounded, 'Laser Pointer', _mode == ScreenMode.annotate && _tool == AnnotationTool.laser, () {
                  setState(() {
                    _mode = ScreenMode.annotate;
                    _tool = AnnotationTool.laser;
                  });
                }),
                _railBtn(p, Icons.auto_fix_off_outlined, 'Eraser', _mode == ScreenMode.annotate && _tool == AnnotationTool.eraser, () {
                  setState(() {
                    _mode = ScreenMode.annotate;
                    _tool = AnnotationTool.eraser;
                  });
                }),
                if (_mode == ScreenMode.annotate) ...[
                  const SizedBox(height: 4),
                  ..._inkPalette.map((col) {
                    final sel = _inkColor == col;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: InkWell(
                        onTap: () {
                          widget.conn.triggerHaptic();
                          setState(() => _inkColor = col);
                        },
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: col,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: sel ? p.accent : p.border,
                              width: sel ? 2.4 : 1.0,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 4),
                ],
                _railBtn(p, Icons.undo_rounded, 'Undo Stroke', false, () {
                  if (_strokes.isNotEmpty) {
                    setState(() => _strokes.removeLast());
                  }
                }),
                _railBtn(p, Icons.delete_sweep_outlined, 'Clear Drawings', false, () {
                  setState(() {
                    _strokes.clear();
                    _activeStroke = null;
                    _laserPoint = null;
                  });
                }),
                const SizedBox(height: 6),
                _railBtn(p, Icons.pan_tool_alt_outlined, 'Palm Rejection', _palmRejection, () {
                  setState(() => _palmRejection = !_palmRejection);
                }),
                _railBtn(p, _streaming ? Icons.pause_rounded : Icons.play_arrow_rounded, 'Pause Stream', !_streaming, () {
                  setState(() => _streaming = !_streaming);
                }),
                _railBtn(p, Icons.keyboard_outlined, 'Keyboard', _showKeyboardBar, () {
                  setState(() => _showKeyboardBar = !_showKeyboardBar);
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _railBtn(DeckPalette p, IconData icon, String tip, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: tip,
        child: InkWell(
          onTap: () {
            widget.conn.triggerHaptic();
            onTap();
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: active ? p.accentSoft : p.subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active ? p.accent : p.border),
            ),
            child: Icon(icon, size: 18, color: active ? p.accent : p.textPrimary),
          ),
        ),
      ),
    );
  }

  Widget _buildTrackpad(DeckPalette p) {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () {
              widget.conn.triggerHaptic();
              widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'left'});
            },
            onScaleUpdate: (details) {
              if (details.pointerCount >= 2) {
                final dy = (details.focalPointDelta.dy * 6).round();
                if (dy != 0) {
                  widget.conn.sendTrackpadEvent({'action': 'scroll', 'dy': dy});
                }
              } else {
                final dx = details.focalPointDelta.dx * 1.65;
                final dy = details.focalPointDelta.dy * 1.65;
                if (dx.abs() > 0.3 || dy.abs() > 0.3) {
                  widget.conn.sendTrackpadEvent({'action': 'move', 'dx': dx, 'dy': dy});
                }
              }
            },
            child: GlassCard(
              palette: p,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.touch_app_outlined, size: 36, color: p.accent),
                    const SizedBox(height: 8),
                    Text('Precision Multi-Touch Trackpad', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    const SizedBox(height: 4),
                    Text('1-finger move & tap-to-click  •  2-finger smooth scroll', style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  widget.conn.triggerHaptic();
                  widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'left'});
                },
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                child: const Text('Left Click'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  widget.conn.triggerHaptic();
                  setState(() => _dragLock = !_dragLock);
                  widget.conn.sendTrackpadEvent({'action': _dragLock ? 'down' : 'up'});
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  foregroundColor: _dragLock ? p.accent : p.textPrimary,
                ),
                child: Text(_dragLock ? 'Drag Lock ON' : 'Drag Lock'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  widget.conn.triggerHaptic();
                  widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'right'});
                },
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                child: const Text('Right Click'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Toggle Keyboard',
              onPressed: () => setState(() => _showKeyboardBar = !_showKeyboardBar),
              icon: Icon(Icons.keyboard_outlined, color: _showKeyboardBar ? p.accent : p.textPrimary),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeyboardBar(DeckPalette p) {
    return GlassCard(
      palette: p,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _kbCtrl,
              style: TextStyle(color: p.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Type text to send directly to laptop...',
                hintStyle: TextStyle(color: p.textMuted, fontSize: 12),
                border: InputBorder.none,
              ),
              onSubmitted: (val) {
                if (val.isNotEmpty) {
                  widget.conn.sendTypedText(val);
                  _kbCtrl.clear();
                }
              },
            ),
          ),
          IconButton(
            tooltip: 'Backspace',
            onPressed: () => widget.conn.sendCommand({'type': 'hotkey', 'combo': 'backspace'}),
            icon: Icon(Icons.backspace_outlined, size: 18, color: p.textMuted),
          ),
          IconButton(
            tooltip: 'Enter',
            onPressed: () => widget.conn.sendCommand({'type': 'hotkey', 'combo': 'enter'}),
            icon: Icon(Icons.keyboard_return_rounded, size: 18, color: p.textMuted),
          ),
          FilledButton(
            onPressed: () {
              final val = _kbCtrl.text;
              if (val.isNotEmpty) {
                widget.conn.sendTypedText(val);
                _kbCtrl.clear();
              }
            },
            style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black),
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }
}
