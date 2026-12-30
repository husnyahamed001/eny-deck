import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/annotation_canvas.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';
import '../widgets/presenter_view.dart';

// 4 focused modes (Hick's Law): Live Mirror (smart Touch/Stylus), Laser & Draw, Trackpad, Presenter
enum ScreenMode { liveMirror, annotate, trackpad, presenter }

enum ScreenQualityPreset {
  performance('60 FPS', 720, 52, 60),
  balanced('30 FPS', 960, 64, 30),
  crisp('20 FPS', 1280, 76, 20);

  final String label;
  final int width;
  final int quality;
  final int fps;
  const ScreenQualityPreset(this.label, this.width, this.quality, this.fps);
}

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

class _ScreenTabViewState extends State<ScreenTabView> with TickerProviderStateMixin {
  static const List<Color> _inkPalette = [
    Color(0xFFFF3B30),
    Color(0xFF38BDF8),
    Color(0xFFF59E0B),
    Color(0xFF22C55E),
    Color(0xFFFFFFFF),
  ];

  static const List<double> _strokeWidths = [2.6, 4.4, 7.6];

  ScreenMode _mode = ScreenMode.liveMirror;
  int _selectedHwnd = 0;
  String _selectedLabel = 'Full Screen';
  bool _streaming = true;
  ScreenQualityPreset _preset = ScreenQualityPreset.balanced;
  Uint8List? _frameBytes;
  int _srcWidth = 1920;
  int _srcHeight = 1080;
  int _fps = 0;
  int _framesThisSec = 0;
  WebSocketChannel? _screenWs;
  StreamSubscription? _screenSub;
  Timer? _wsReconnectTimer;
  Timer? _fpsTimer;
  Timer? _animTickTimer;

  // Smart Touch / Stylus input (Palm Rejection OFF by default on phones; auto-engages on stylus!)
  bool _stylusDetected = false;
  bool _palmRejection = false;
  double _penPressure = 0.0;
  double _penTiltDeg = 0.0;
  bool _penActive = false;

  // Full-Screen Floating Pill & Pinch-to-Zoom
  bool _fsChromeVisible = true;
  Timer? _fsHideTimer;
  bool _zoomMode = false;
  final TransformationController _zoomCtrl = TransformationController();

  // Live Laptop Overlay & Annotation state
  bool _showOnLaptop = true;
  AnnotationTool _tool = AnnotationTool.laser;
  Color _inkColor = const Color(0xFFFF3B30);
  double _strokeWidth = 4.4;
  final List<InkStroke> _strokes = [];
  final List<InkStroke> _redoStack = [];
  InkStroke? _activeStroke;
  Offset? _laserNorm;
  final List<LaserTrailSample> _laserTrail = [];
  final List<BullseyePing> _pings = [];
  Offset? _laserDownPos;
  int _laserDownMs = 0;
  int _lastOverlayMoveMs = 0;
  bool _showToolPopover = false;

  // Trackpad & Soft Keyboard
  bool _dragLock = false;
  bool _showKeyboardBar = false;
  double _trackpadSensitivity = 1.75;
  int _trackpadMaxPointers = 0;
  bool _trackpadMoved = false;
  final _kbCtrl = TextEditingController();
  bool _kbJustSent = false;

  // Loader animation controller (#1 Comet Ring)
  late final AnimationController _cometCtrl;

  @override
  void initState() {
    super.initState();
    _cometCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
    widget.conn.refreshOpenWindows();
    _startFrameLoop();
  }

  @override
  void dispose() {
    if (_dragLock) {
      widget.conn.sendTrackpadEvent({'action': 'up'});
      _dragLock = false;
    }
    if (_laserNorm != null) {
      widget.conn.sendOverlayEvent({'action': 'laser_off'});
    }
    _closeScreenStream();
    _wsReconnectTimer?.cancel();
    _fpsTimer?.cancel();
    _animTickTimer?.cancel();
    _fsHideTimer?.cancel();
    _cometCtrl.dispose();
    _zoomCtrl.dispose();
    _kbCtrl.dispose();
    super.dispose();
  }

  bool get _needsStream => _streaming && _mode != ScreenMode.trackpad && _mode != ScreenMode.presenter;

  String _colorToHex(Color c) {
    final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '#$r$g$b'.toUpperCase();
  }

  void _ensureAnimTicker() {
    if (_animTickTimer != null) return;
    _animTickTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      _laserTrail.removeWhere((s) => now - s.tsMs > 240);
      _pings.removeWhere((p) => now - p.startedAtMs > 580);
      _strokes.removeWhere((s) => s.autoFade && s.finishedAtMs > 0 && now - s.finishedAtMs > 3300);
      final hasFade = _strokes.any((s) => s.autoFade);
      if (_laserTrail.isEmpty && _pings.isEmpty && !hasFade) {
        _animTickTimer?.cancel();
        _animTickTimer = null;
      }
      setState(() {});
    });
  }

  void _startFrameLoop() {
    _fpsTimer?.cancel();
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _fps = _framesThisSec;
        _framesThisSec = 0;
      });
    });
    _connectScreenStream();
  }

  void _closeScreenStream() {
    _screenSub?.cancel();
    _screenSub = null;
    try {
      _screenWs?.sink.close();
    } catch (_) {}
    _screenWs = null;
  }

  void _sendStreamConfig() {
    final ws = _screenWs;
    if (ws == null) return;
    try {
      ws.sink.add(jsonEncode({
        'type': 'config',
        'hwnd': _selectedHwnd,
        'w': _preset.width,
        'q': _preset.quality,
        'fps': _preset.fps,
        'paused': !_needsStream,
      }));
    } catch (_) {}
  }

  void _connectScreenStream() {
    _wsReconnectTimer?.cancel();
    _closeScreenStream();
    if (!mounted || widget.conn.activeHost == null) {
      _scheduleStreamReconnect();
      return;
    }
    final ch = widget.conn.openScreenStream(
      hwnd: _selectedHwnd,
      width: _preset.width,
      quality: _preset.quality,
      fps: _preset.fps,
    );
    if (ch == null) {
      _scheduleStreamReconnect();
      return;
    }
    _screenWs = ch;
    _screenSub = ch.stream.listen(
      (msg) {
        if (!mounted) return;
        if (msg is List<int>) {
          final bytes = msg is Uint8List ? msg : Uint8List.fromList(msg);
          if (bytes.isNotEmpty) {
            _framesThisSec += 1;
            setState(() => _frameBytes = bytes);
            try {
              ch.sink.add('{"type":"ack"}');
            } catch (_) {}
          }
        } else if (msg is String) {
          try {
            final obj = jsonDecode(msg);
            if (obj is Map && obj['event'] == 'meta') {
              final sw = (obj['src_w'] is int) ? obj['src_w'] as int : _srcWidth;
              final sh = (obj['src_h'] is int) ? obj['src_h'] as int : _srcHeight;
              if (sw > 0 && sh > 0) {
                setState(() {
                  _srcWidth = sw;
                  _srcHeight = sh;
                });
              }
            }
          } catch (_) {}
        }
      },
      onError: (_) => _scheduleStreamReconnect(),
      onDone: () => _scheduleStreamReconnect(),
      cancelOnError: true,
    );
    if (!_needsStream) {
      _sendStreamConfig();
    }
  }

  void _scheduleStreamReconnect() {
    if (!mounted) return;
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) _connectScreenStream();
    });
  }

  /// Computes the exact BoxFit.contain rectangle for the laptop screen inside [boxSize].
  Rect _computeFittedRect(Size boxSize) {
    if (boxSize.width <= 0 || boxSize.height <= 0) return Rect.zero;
    final srcAspect = (_srcWidth > 0 && _srcHeight > 0) ? (_srcWidth / _srcHeight) : (16.0 / 9.0);
    final boxAspect = boxSize.width / boxSize.height;
    double w, h;
    if (boxAspect > srcAspect) {
      h = boxSize.height;
      w = h * srcAspect;
    } else {
      w = boxSize.width;
      h = w / srcAspect;
    }
    final left = (boxSize.width - w) * 0.5;
    final top = (boxSize.height - h) * 0.5;
    return Rect.fromLTWH(left, top, w, h);
  }

  void _kickFsHideTimer() {
    _fsHideTimer?.cancel();
    if (!widget.conn.fullscreenMode) return;
    _fsHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.conn.fullscreenMode && !_showToolPopover && !_showKeyboardBar) {
        setState(() => _fsChromeVisible = false);
      }
    });
  }

  Future<void> _toggleImmersiveFullscreen() async {
    widget.conn.triggerHaptic();
    final next = !widget.conn.fullscreenMode;
    setState(() {
      _fsChromeVisible = true;
      _showToolPopover = false;
    });
    await widget.conn.setImmersiveFullscreen(next, landscape: next && !widget.isWide);
    if (next) _kickFsHideTimer();
  }

  void _handleCanvasPointer(String action, PointerEvent evt, Size boxSize, Rect fittedRect) {
    if (_zoomMode) return;
    final isStylus = evt.kind == PointerDeviceKind.stylus || evt.kind == PointerDeviceKind.invertedStylus;
    if (isStylus && !_stylusDetected) {
      // Auto-enable palm rejection only when a real stylus (S Pen / Apple Pencil) touches the screen
      setState(() {
        _stylusDetected = true;
        _palmRejection = true;
      });
    }
    if (_palmRejection && !isStylus && evt.kind == PointerDeviceKind.touch) {
      return;
    }
    if (fittedRect.width <= 1 || fittedRect.height <= 1) return;

    final nx = ((evt.localPosition.dx - fittedRect.left) / fittedRect.width).clamp(0.0, 1.0);
    final ny = ((evt.localPosition.dy - fittedRect.top) / fittedRect.height).clamp(0.0, 1.0);
    final norm = Offset(nx, ny);
    final pressure = (evt.pressureMax > evt.pressureMin)
        ? ((evt.pressure - evt.pressureMin) / (evt.pressureMax - evt.pressureMin)).clamp(0.0, 1.0)
        : 0.65;
    final tiltDeg = (evt.tilt * 180.0 / math.pi).clamp(0.0, 90.0);
    final barrel = (evt.buttons & kSecondaryStylusButton) != 0 || (evt.buttons & kSecondaryMouseButton) != 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (_mode == ScreenMode.annotate) {
      if (_tool == AnnotationTool.laser || _tool == AnnotationTool.spotlight) {
        final isSpot = _tool == AnnotationTool.spotlight;
        if (action == 'down') {
          _laserDownPos = evt.localPosition;
          _laserDownMs = now;
        }
        if (action == 'up') {
          final wasTap = _laserDownPos != null &&
              (evt.localPosition - _laserDownPos!).distance < 14 &&
              (now - _laserDownMs) < 260;
          if (wasTap) {
            _pings.add(BullseyePing(norm, _inkColor, now));
            _ensureAnimTicker();
            if (_showOnLaptop) {
              widget.conn.sendOverlayEvent({
                'action': 'laser_ping',
                'x': nx,
                'y': ny,
                'hwnd': _selectedHwnd,
                'color': _colorToHex(_inkColor),
              });
            }
          }
          setState(() => _laserNorm = null);
          if (_showOnLaptop) {
            widget.conn.sendOverlayEvent({'action': 'laser_off'});
          }
          return;
        }
        if (!isSpot) {
          _laserTrail.add(LaserTrailSample(norm, now));
          if (_laserTrail.length > 18) _laserTrail.removeAt(0);
          _ensureAnimTicker();
        }
        setState(() => _laserNorm = norm);
        if (_showOnLaptop && (action == 'down' || now - _lastOverlayMoveMs >= 16)) {
          _lastOverlayMoveMs = now;
          widget.conn.sendOverlayEvent({
            'action': 'laser_move',
            'x': nx,
            'y': ny,
            'hwnd': _selectedHwnd,
            'mode': isSpot ? 'spotlight' : 'comet',
            'color': _colorToHex(_inkColor),
          });
        }
        return;
      }

      if (_tool == AnnotationTool.eraser) {
        if (action == 'down' || action == 'move') {
          const hitNorm = 0.032;
          setState(() {
            _strokes.removeWhere((s) => s.points.any((pt) => (pt.norm - norm).distance < hitNorm));
          });
          if (_showOnLaptop && now - _lastOverlayMoveMs >= 24) {
            _lastOverlayMoveMs = now;
            widget.conn.sendOverlayEvent({
              'action': 'erase',
              'x': nx,
              'y': ny,
              'hwnd': _selectedHwnd,
              'radius': 28,
            });
          }
        }
        return;
      }

      // Pen / Highlighter / Auto-Fade Ink
      final isHi = _tool == AnnotationTool.highlighter;
      final isAutoFade = _tool == AnnotationTool.autoFade;
      if (action == 'down') {
        final id = 's-$now';
        setState(() {
          _redoStack.clear();
          _activeStroke = InkStroke(
            id: id,
            points: [InkPoint(norm, pressure)],
            color: _inkColor,
            baseWidth: _strokeWidth,
            isHighlighter: isHi,
            autoFade: isAutoFade,
          );
        });
        if (_showOnLaptop) {
          widget.conn.sendOverlayEvent({
            'action': 'stroke_start',
            'id': id,
            'x': nx,
            'y': ny,
            'hwnd': _selectedHwnd,
            'pressure': pressure,
            'color': _colorToHex(_inkColor),
            'width': _strokeWidth,
            'highlighter': isHi,
            'auto_fade': isAutoFade,
          });
        }
      } else if (action == 'move' && _activeStroke != null) {
        setState(() {
          _activeStroke = _activeStroke!.copyWith(
            points: [..._activeStroke!.points, InkPoint(norm, pressure)],
          );
        });
        if (_showOnLaptop && now - _lastOverlayMoveMs >= 16) {
          _lastOverlayMoveMs = now;
          widget.conn.sendOverlayEvent({
            'action': 'stroke_move',
            'x': nx,
            'y': ny,
            'hwnd': _selectedHwnd,
            'pressure': pressure,
          });
        }
      } else if (action == 'up' && _activeStroke != null) {
        final finished = _activeStroke!.copyWith(finishedAtMs: now);
        setState(() {
          _strokes.add(finished);
          _activeStroke = null;
        });
        if (finished.autoFade) _ensureAnimTicker();
        if (_showOnLaptop) {
          widget.conn.sendOverlayEvent({'action': 'stroke_end'});
        }
      }
      return;
    }

    // Live Mirror mode -> Direct Touch / Stylus control mapped pixel-accurately to laptop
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

  void _undoStroke() {
    if (_strokes.isEmpty) return;
    widget.conn.triggerHaptic();
    setState(() {
      _redoStack.add(_strokes.removeLast());
    });
    if (_showOnLaptop) widget.conn.sendOverlayEvent({'action': 'undo'});
  }

  void _redoStroke() {
    if (_redoStack.isEmpty) return;
    widget.conn.triggerHaptic();
    final restored = _redoStack.removeLast().copyWith(finishedAtMs: DateTime.now().millisecondsSinceEpoch);
    setState(() => _strokes.add(restored));
    if (restored.autoFade) _ensureAnimTicker();
    if (_showOnLaptop) widget.conn.sendOverlayEvent({'action': 'redo'});
  }

  void _clearAllDrawings() {
    widget.conn.triggerHaptic(heavy: true);
    setState(() {
      _strokes.clear();
      _redoStack.clear();
      _activeStroke = null;
      _laserNorm = null;
      _laserTrail.clear();
      _pings.clear();
    });
    if (_showOnLaptop) widget.conn.sendOverlayEvent({'action': 'clear'});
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
                    _sendStreamConfig();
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
                          _sendStreamConfig();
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

  void _setMode(ScreenMode m) {
    widget.conn.triggerHaptic();
    if (_dragLock && m != ScreenMode.trackpad) {
      widget.conn.sendTrackpadEvent({'action': 'up'});
      _dragLock = false;
    }
    if (_laserNorm != null && m != ScreenMode.annotate) {
      _laserNorm = null;
      widget.conn.sendOverlayEvent({'action': 'laser_off'});
    }
    setState(() {
      _mode = m;
      _showToolPopover = false;
    });
    _sendStreamConfig();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isFs = widget.conn.fullscreenMode;

    // Immersive Full-Screen Mode (iPhone & Android Tablet)
    if (isFs && (_mode == ScreenMode.liveMirror || _mode == ScreenMode.annotate)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black, child: _buildLiveCanvas(p, fullscreen: true)),
          // Auto-hiding Floating Quick-Pill (#8 Floating Toolbar)
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: IgnorePointer(
              ignoring: !_fsChromeVisible,
              child: AnimatedOpacity(
                duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                opacity: _fsChromeVisible ? 1.0 : 0.0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: p.surfaceSolid.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: p.border),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _fsPillAction(p, Icons.fullscreen_exit_rounded, 'Exit', false, _toggleImmersiveFullscreen),
                          _fsPillAction(p, Icons.screen_rotation_rounded, widget.conn.landscapeLocked ? 'Locked' : 'Rotate', widget.conn.landscapeLocked, () {
                            widget.conn.triggerHaptic();
                            widget.conn.toggleLandscapeLock();
                            _kickFsHideTimer();
                          }),
                          _fsPillAction(p, _mode == ScreenMode.annotate ? Icons.flare_rounded : Icons.touch_app_outlined,
                              _mode == ScreenMode.annotate ? 'Draw' : 'Control', _mode == ScreenMode.annotate, () {
                            _setMode(_mode == ScreenMode.annotate ? ScreenMode.liveMirror : ScreenMode.annotate);
                            _kickFsHideTimer();
                          }),
                          _fsPillAction(p, Icons.zoom_in_rounded, _zoomMode ? 'Pan/Zoom' : 'Zoom', _zoomMode, () {
                            widget.conn.triggerHaptic();
                            setState(() {
                              _zoomMode = !_zoomMode;
                              if (!_zoomMode) _zoomCtrl.value = Matrix4.identity();
                            });
                            _kickFsHideTimer();
                          }),
                          _fsPillAction(p, Icons.speed_rounded, _preset.label, false, () {
                            widget.conn.triggerHaptic();
                            final presets = ScreenQualityPreset.values;
                            setState(() => _preset = presets[(presets.indexOf(_preset) + 1) % presets.length]);
                            _sendStreamConfig();
                            _kickFsHideTimer();
                          }),
                          _fsPillAction(p, Icons.keyboard_outlined, 'Keys', _showKeyboardBar, () {
                            setState(() => _showKeyboardBar = !_showKeyboardBar);
                          }),
                          const SizedBox(width: 6),
                          OdometerNumber(
                            value: _fps,
                            suffix: ' FPS',
                            reduceMotion: widget.conn.reduceMotion,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Subtle edge handle to bring Floating Quick-Pill back when hidden
          if (!_fsChromeVisible)
            Positioned(
              top: 8,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: () {
                    widget.conn.triggerHaptic();
                    setState(() => _fsChromeVisible = true);
                    _kickFsHideTimer();
                  },
                  child: Container(
                    width: 64,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                    ),
                    child: Container(
                      width: 28,
                      height: 3.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_showKeyboardBar)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _buildKeyboardBar(p),
            ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.all(widget.isCompact ? 8 : 12),
      child: Column(
        children: [
          // Top control bar: 4-Mode Gliding Tab (#25) + Window Picker + Quality/FPS + Full-Screen
          GlassCard(
            palette: p,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              children: [
                _buildGlidingModeBar(p),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Flexible(
                      child: InkWell(
                        onTap: () => _openWindowPicker(p),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: p.subtleBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_selectedHwnd == 0 ? Icons.desktop_windows_outlined : Icons.web_asset_rounded, size: 15, color: p.accent),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _selectedLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () {
                        widget.conn.triggerHaptic();
                        final presets = ScreenQualityPreset.values;
                        final next = presets[(presets.indexOf(_preset) + 1) % presets.length];
                        setState(() => _preset = next);
                        _sendStreamConfig();
                      },
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: p.accent.withValues(alpha: 0.5)),
                        ),
                        child: Text(
                          _preset.label,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.accent),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.subtleBg,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: p.border),
                      ),
                      child: OdometerNumber(
                        value: _fps,
                        suffix: ' FPS',
                        reduceMotion: widget.conn.reduceMotion,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.accent),
                      ),
                    ),
                    if (_mode == ScreenMode.liveMirror || _mode == ScreenMode.annotate) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: _toggleImmersiveFullscreen,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.accent.withValues(alpha: 0.55)),
                          ),
                          child: Icon(Icons.fullscreen_rounded, size: 18, color: p.accent),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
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
                        : _buildLiveCanvas(p, fullscreen: false),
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

  /// #25 Gliding Tab — 4-mode spring-gliding segmented control with zero horizontal overflow on 375px screens.
  Widget _buildGlidingModeBar(DeckPalette p) {
    const items = <(ScreenMode, IconData, String)>[
      (ScreenMode.liveMirror, Icons.monitor_rounded, 'Mirror'),
      (ScreenMode.annotate, Icons.flare_rounded, 'Laser & Draw'),
      (ScreenMode.trackpad, Icons.touch_app_outlined, 'Trackpad'),
      (ScreenMode.presenter, Icons.slideshow_rounded, 'Presenter'),
    ];
    final activeIdx = items.indexWhere((e) => e.$1 == _mode).clamp(0, items.length - 1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final segW = constraints.maxWidth / items.length;
        return Container(
          height: 44,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: p.subtleBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
                curve: MotionCurves.snappy,
                left: activeIdx * (segW - 1.5),
                top: 0,
                bottom: 0,
                width: math.max(44, segW - 4.5),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.accent.withValues(alpha: 0.65)),
                  ),
                ),
              ),
              Row(
                children: items.map((item) {
                  final active = _mode == item.$1;
                  return Expanded(
                    child: InkWell(
                      onTap: () => _setMode(item.$1),
                      borderRadius: BorderRadius.circular(11),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(item.$2, size: 15, color: active ? p.accent : p.textMuted),
                            if (!widget.isCompact || active) ...[
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  item.$3,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: active ? p.accent : p.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _fsPillAction(DeckPalette p, IconData icon, String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: active ? p.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: active ? p.accent : Colors.transparent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? p.accent : p.textPrimary),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? p.accent : p.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveCanvas(DeckPalette p, {required bool fullscreen}) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final canvasViewport = LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final fitted = _computeFittedRect(size);

        final content = Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(fullscreen ? 0 : 14),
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
                          // Loader #1: Comet Ring
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: AnimatedBuilder(
                              animation: _cometCtrl,
                              builder: (_, __) => CustomPaint(
                                painter: _CometRingPainter(
                                  progress: widget.conn.reduceMotion ? 0.25 : _cometCtrl.value,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            widget.conn.activeHost == null
                                ? 'Connect to your laptop to mirror screen'
                                : 'Connecting 30-60 FPS screen stream...',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
            ),
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerHover: (e) => _handleCanvasPointer('hover', e, size, fitted),
                onPointerDown: (e) => _handleCanvasPointer('down', e, size, fitted),
                onPointerMove: (e) => _handleCanvasPointer('move', e, size, fitted),
                onPointerUp: (e) => _handleCanvasPointer('up', e, size, fitted),
                onPointerCancel: (e) => _handleCanvasPointer('up', e, size, fitted),
                child: CustomPaint(
                  painter: AnnotationOverlayPainter(
                    fittedRect: fitted,
                    strokes: _strokes,
                    activeStroke: _activeStroke,
                    laserNorm: _laserNorm,
                    isSpotlight: _tool == AnnotationTool.spotlight,
                    laserColor: _inkColor,
                    laserTrail: _laserTrail,
                    pings: _pings,
                    nowMs: nowMs,
                  ),
                ),
              ),
            ),
            // Live Stylus HUD only when stylus is actively detected
            if (_stylusDetected && _penActive && _mode == ScreenMode.liveMirror)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: p.accent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.edit_rounded, size: 13, color: p.accent),
                      const SizedBox(width: 6),
                      Text(
                        'Stylus ${(_penPressure * 100).round()}%  |  Tilt ${_penTiltDeg.round()}°',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            // Pop-out Style & Options drawer (#26 Menu from the Button)
            if (_showToolPopover)
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  width: 224,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceSolid.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('Show on Laptop', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
                          const Spacer(),
                          SquashToggle(
                            value: _showOnLaptop,
                            activeColor: p.accent,
                            inactiveColor: p.border,
                            reduceMotion: widget.conn.reduceMotion,
                            onChanged: (v) {
                              widget.conn.triggerHaptic();
                              setState(() => _showOnLaptop = v);
                              if (!v) widget.conn.sendOverlayEvent({'action': 'clear'});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text('Palm Rejection', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
                          const Spacer(),
                          SquashToggle(
                            value: _palmRejection,
                            activeColor: p.accent,
                            inactiveColor: p.border,
                            reduceMotion: widget.conn.reduceMotion,
                            onChanged: (v) {
                              widget.conn.triggerHaptic();
                              setState(() => _palmRejection = v);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('Ink & Laser Color', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textMuted)),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: _inkPalette.map((col) {
                          final sel = _inkColor == col;
                          return GestureDetector(
                            onTap: () {
                              widget.conn.triggerHaptic();
                              setState(() => _inkColor = col);
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: sel ? p.accent : Colors.transparent, width: 2),
                              ),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: col,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: p.border),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Text('Stroke Size', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textMuted)),
                      const SizedBox(height: 6),
                      Row(
                        children: _strokeWidths.map((w) {
                          final sel = (_strokeWidth - w).abs() < 0.2;
                          final label = w < 3 ? 'Thin' : (w < 6 ? 'Med' : 'Bold');
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () {
                                  widget.conn.triggerHaptic();
                                  setState(() => _strokeWidth = w);
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: sel ? p.accentSoft : p.subtleBg,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: sel ? p.accent : p.border),
                                  ),
                                  child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? p.accent : p.textPrimary)),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      // #7 Hold to Confirm (Hold to Clear Drawings)
                      HoldToConfirmButton(
                        fillColor: p.danger,
                        holdDuration: const Duration(milliseconds: 900),
                        borderRadius: BorderRadius.circular(10),
                        reduceMotion: widget.conn.reduceMotion,
                        onConfirmed: () {
                          widget.conn.triggerHaptic();
                          _clearAllDrawings();
                          setState(() => _showToolPopover = false);
                        },
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          decoration: BoxDecoration(
                            color: p.danger.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.danger.withValues(alpha: 0.45)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.delete_sweep_outlined, size: 16, color: p.danger),
                              const SizedBox(width: 6),
                              Text(
                                'Hold to Clear All',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.danger),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );

        if (_zoomMode) {
          return InteractiveViewer(
            transformationController: _zoomCtrl,
            minScale: 1.0,
            maxScale: 3.2,
            child: content,
          );
        }
        return content;
      },
    );

    if (fullscreen) {
      return Row(
        children: [
          Expanded(child: canvasViewport),
          if (_fsChromeVisible && _mode == ScreenMode.annotate)
            Container(
              width: 58,
              color: Colors.black.withValues(alpha: 0.72),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: _buildToolRailColumn(p),
            ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: GlassCard(
            palette: p,
            padding: const EdgeInsets.all(6),
            child: canvasViewport,
          ),
        ),
        const SizedBox(width: 8),
        GlassCard(
          palette: p,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          child: SizedBox(width: 48, child: _buildToolRailColumn(p)),
        ),
      ],
    );
  }

  /// 44x44px Fitts's Law Tool Dock
  Widget _buildToolRailColumn(DeckPalette p) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _railBtn(p, Icons.flare_rounded, 'Comet Laser', _mode == ScreenMode.annotate && _tool == AnnotationTool.laser, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.laser;
            });
          }),
          _railBtn(p, Icons.highlight_rounded, 'Spotlight Dimmer', _mode == ScreenMode.annotate && _tool == AnnotationTool.spotlight, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.spotlight;
            });
          }),
          _railBtn(p, Icons.edit_rounded, 'Pen', _mode == ScreenMode.annotate && _tool == AnnotationTool.pen, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.pen;
            });
          }),
          _railBtn(p, Icons.auto_awesome_motion_rounded, 'Auto-Fade Ink (3s)', _mode == ScreenMode.annotate && _tool == AnnotationTool.autoFade, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.autoFade;
            });
          }),
          _railBtn(p, Icons.border_color_outlined, 'Highlighter', _mode == ScreenMode.annotate && _tool == AnnotationTool.highlighter, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.highlighter;
            });
          }),
          _railBtn(p, Icons.auto_fix_off_outlined, 'Eraser', _mode == ScreenMode.annotate && _tool == AnnotationTool.eraser, () {
            setState(() {
              _mode = ScreenMode.annotate;
              _tool = AnnotationTool.eraser;
            });
          }),
          const SizedBox(height: 4),
          _railBtn(p, Icons.palette_outlined, 'Colors, Size & Clear', _showToolPopover, () {
            setState(() => _showToolPopover = !_showToolPopover);
          }, badgeColor: _inkColor),
          _railBtn(p, Icons.undo_rounded, 'Undo', false, _undoStroke),
          _railBtn(p, Icons.redo_rounded, 'Redo', false, _redoStroke),
          _railBtn(p, _zoomMode ? Icons.zoom_out_map_rounded : Icons.zoom_in_rounded, _zoomMode ? 'Exit Zoom' : 'Pinch Zoom', _zoomMode, () {
            setState(() {
              _zoomMode = !_zoomMode;
              if (!_zoomMode) _zoomCtrl.value = Matrix4.identity();
            });
          }),
          _railBtn(p, _streaming ? Icons.pause_rounded : Icons.play_arrow_rounded, _streaming ? 'Pause Stream' : 'Resume Stream', !_streaming, () {
            setState(() => _streaming = !_streaming);
            _sendStreamConfig();
          }),
          _railBtn(p, Icons.keyboard_outlined, 'Keyboard', _showKeyboardBar, () {
            setState(() => _showKeyboardBar = !_showKeyboardBar);
          }),
        ],
      ),
    );
  }

  Widget _railBtn(DeckPalette p, IconData icon, String tip, bool active, VoidCallback onTap, {Color? badgeColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: tip,
        child: InkWell(
          onTap: () {
            widget.conn.triggerHaptic();
            onTap();
          },
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: active ? p.accentSoft : p.subtleBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: active ? p.accent : p.border),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 19, color: active ? p.accent : p.textPrimary),
                if (badgeColor != null)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: badgeColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black, width: 1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Trackpad Pro: 1-finger move/tap, 2-finger tap = Right Click, 2-finger H+V scroll, sensitivity
  Widget _buildTrackpad(DeckPalette p) {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () {
              widget.conn.triggerHaptic();
              widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'left'});
            },
            onScaleStart: (details) {
              _trackpadMaxPointers = details.pointerCount;
              _trackpadMoved = false;
            },
            onScaleUpdate: (details) {
              if (details.pointerCount > _trackpadMaxPointers) {
                _trackpadMaxPointers = details.pointerCount;
              }
              if (details.pointerCount >= 2) {
                final dy = (details.focalPointDelta.dy * 6).round();
                final dx = (details.focalPointDelta.dx * 5).round();
                if (dy.abs() > 1 || dx.abs() > 1) {
                  _trackpadMoved = true;
                  widget.conn.sendTrackpadEvent({'action': 'scroll', 'dy': dy, 'dx': dx});
                }
              } else {
                final dx = details.focalPointDelta.dx * _trackpadSensitivity;
                final dy = details.focalPointDelta.dy * _trackpadSensitivity;
                if (dx.abs() > 0.3 || dy.abs() > 0.3) {
                  _trackpadMoved = true;
                  widget.conn.sendTrackpadEvent({'action': 'move', 'dx': dx, 'dy': dy});
                }
              }
            },
            onScaleEnd: (_) {
              if (_trackpadMaxPointers >= 2 && !_trackpadMoved) {
                widget.conn.triggerHaptic();
                widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'right'});
              }
              _trackpadMaxPointers = 0;
              _trackpadMoved = false;
            },
            child: GlassCard(
              palette: p,
              child: Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.touch_app_outlined, size: 36, color: p.accent),
                        const SizedBox(height: 8),
                        Text('Precision Multi-Touch Trackpad', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary)),
                        const SizedBox(height: 4),
                        Text(
                          '1-finger move & tap  |  2-finger tap right-click  |  2-finger scroll',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: InkWell(
                      onTap: () {
                        widget.conn.triggerHaptic();
                        setState(() {
                          _trackpadSensitivity = _trackpadSensitivity < 1.5
                              ? 1.75
                              : (_trackpadSensitivity < 2.2 ? 2.5 : 1.2);
                        });
                      },
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: p.subtleBg,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          'Speed ${_trackpadSensitivity.toStringAsFixed(1)}x',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.accent),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    widget.conn.triggerHaptic();
                    widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'left'});
                  },
                  child: const Text('Left Click'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    widget.conn.triggerHaptic();
                    setState(() => _dragLock = !_dragLock);
                    widget.conn.sendTrackpadEvent({'action': _dragLock ? 'down' : 'up'});
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _dragLock ? p.accent : p.textPrimary,
                  ),
                  child: Text(_dragLock ? 'Drag ON' : 'Drag Lock'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    widget.conn.triggerHaptic();
                    widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'right'});
                  },
                  child: const Text('Right Click'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 46,
              height: 46,
              child: IconButton.outlined(
                tooltip: 'Toggle Keyboard',
                onPressed: () => setState(() => _showKeyboardBar = !_showKeyboardBar),
                icon: Icon(Icons.keyboard_outlined, color: _showKeyboardBar ? p.accent : p.textPrimary),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _sendKeyboardText() {
    final val = _kbCtrl.text;
    if (val.isEmpty) return;
    widget.conn.triggerHaptic();
    widget.conn.sendTypedText(val);
    _kbCtrl.clear();
    setState(() => _kbJustSent = true);
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _kbJustSent = false);
    });
  }

  /// Soft keyboard bar with quick shortcut keys + #22 Paper Plane -> #36 Checkmark confirmation
  Widget _buildKeyboardBar(DeckPalette p) {
    const quickKeys = <(String, String)>[
      ('Esc', 'esc'),
      ('Tab', 'tab'),
      ('Copy', 'ctrl+c'),
      ('Paste', 'ctrl+v'),
      ('Undo', 'ctrl+z'),
      ('Win', 'win'),
    ];
    return GlassCard(
      palette: p,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: quickKeys.map((k) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () {
                      widget.conn.triggerHaptic();
                      widget.conn.sendCommand({'type': 'hotkey', 'combo': k.$2});
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.subtleBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(k.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _kbCtrl,
                  textInputAction: TextInputAction.send,
                  style: TextStyle(color: p.textPrimary, fontSize: 16),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Type text to send to laptop...',
                    hintStyle: TextStyle(color: p.textMuted, fontSize: 13),
                    border: InputBorder.none,
                  ),
                  onSubmitted: (_) => _sendKeyboardText(),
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
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _sendKeyboardText,
                  style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black),
                  child: AnimatedSwitcher(
                    duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                    child: _kbJustSent
                        ? const Icon(Icons.check_rounded, key: ValueKey('ok'), size: 18)
                        : const Icon(Icons.send_rounded, key: ValueKey('send'), size: 17),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Code-drawn Loader #1: Comet Ring (from ui-motion-engineer)
class _CometRingPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _CometRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = (size.shortestSide - 6) / 2;
    final rect = Rect.fromCircle(center: c, radius: r);

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = color.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );

    final start = progress * math.pi * 2 - math.pi / 2;
    const sweep = math.pi * 0.72;
    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        colors: [color.withValues(alpha: 0.0), color],
        transform: GradientRotation(start),
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    canvas.drawArc(rect, start, sweep, false, arcPaint);

    final headAngle = start + sweep;
    final head = Offset(c.dx + math.cos(headAngle) * r, c.dy + math.sin(headAngle) * r);
    canvas.drawCircle(head, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _CometRingPainter old) => old.progress != progress || old.color != color;
}
