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

// Smart tablet input routing: Auto-sense (with proximity palm rejection), S Pen only, or Touch only
enum CanvasInputMode {
  auto('Auto', Icons.auto_awesome_rounded),
  spenOnly('S Pen', Icons.edit_rounded),
  touchOnly('Touch', Icons.touch_app_rounded);

  final String label;
  final IconData icon;
  const CanvasInputMode(this.label, this.icon);
}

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

  // Smart Touch / S Pen input (Auto-sense with time-windowed proximity palm rejection)
  CanvasInputMode _inputMode = CanvasInputMode.auto;
  bool _stylusDetected = false;
  int _lastStylusEventMs = 0;
  String _activeInputKind = '';
  double _penPressure = 0.0;
  double _penTiltDeg = 0.0;
  bool _penActive = false;

  // Mirror single-pointer lock, 2-finger scroll, long-press right-click & palm buffer
  int? _mirrorActivePointerId;
  final Map<int, Offset> _mirrorTouchPointers = {};
  Offset? _mirrorLastScrollPos;
  bool _mirrorTwoFingerScroll = false;
  bool _mirrorLeftButtonHeld = false;
  Offset _mirrorLastNorm = const Offset(0.5, 0.5);
  Timer? _mirrorLongPressTimer;
  Offset? _mirrorDownPos;
  bool _mirrorLongPressed = false;
  Timer? _palmBufferTimer;
  Offset? _pendingTouchNorm;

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

  // Trackpad Pro (Raw Listener Multi-Touch State Machine + Sub-Pixel Smoothing) & Soft Keyboard
  bool _dragLock = false;
  bool _leftBtnHeld = false;
  bool _gestureDragging = false;
  bool get _isAnyTrackpadDrag => _dragLock || _leftBtnHeld || _gestureDragging;
  bool _showKeyboardBar = false;
  double _trackpadSensitivity = 1.75;
  final Map<int, Offset> _tpPointers = {};
  final Map<int, Offset> _tpStartPos = {};
  int _tpGestureStartMs = 0;
  int _tpMaxPointers = 0;
  bool _tpMoved = false;
  int _tpLastTapUpMs = 0;
  Offset? _tpLastTapPos;
  bool _tpDoubleTapCandidate = false;
  Timer? _tpDoubleTapHoldTimer;
  double _tpRemDx = 0.0;
  double _tpRemDy = 0.0;
  double _tpQueuedDx = 0.0;
  double _tpQueuedDy = 0.0;
  Timer? _tpFlushTimer;
  final _kbCtrl = TextEditingController();
  bool _kbJustSent = false;
  bool _modCtrl = false;
  bool _modAlt = false;
  bool _modShift = false;
  bool _modWin = false;
  bool _showFnRow = false;
  bool _liveTypeMode = false;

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
    _releaseMirrorPointer();
    _releaseTrackpadState();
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

  void _releaseMirrorPointer() {
    _mirrorLongPressTimer?.cancel();
    _mirrorLongPressTimer = null;
    _palmBufferTimer?.cancel();
    _palmBufferTimer = null;
    _pendingTouchNorm = null;
    if (_mirrorLeftButtonHeld) {
      widget.conn.sendSpenEvent(
        action: 'up',
        x: _mirrorLastNorm.dx,
        y: _mirrorLastNorm.dy,
        hwnd: _selectedHwnd,
        pressure: 0.0,
      );
      _mirrorLeftButtonHeld = false;
    }
    _mirrorActivePointerId = null;
    _mirrorTouchPointers.clear();
    _mirrorLastScrollPos = null;
    _mirrorTwoFingerScroll = false;
    _mirrorLongPressed = false;
    _mirrorDownPos = null;
  }

  void _cycleInputMode() {
    widget.conn.triggerHaptic();
    _releaseMirrorPointer();
    const modes = CanvasInputMode.values;
    setState(() {
      _inputMode = modes[(modes.indexOf(_inputMode) + 1) % modes.length];
    });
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
    final now = DateTime.now().millisecondsSinceEpoch;
    final isStylus = evt.kind == PointerDeviceKind.stylus || evt.kind == PointerDeviceKind.invertedStylus;
    final isTouch = evt.kind == PointerDeviceKind.touch;

    // Input mode gating: Auto (700ms proximity palm rejection + radius filter), S Pen Only, or Touch Only
    if (isStylus) {
      if (_inputMode == CanvasInputMode.touchOnly) return;
      _lastStylusEventMs = now;
      // Cancel any buffered palm-before-pen touch-down immediately
      if (_palmBufferTimer != null) {
        _palmBufferTimer?.cancel();
        _palmBufferTimer = null;
        _pendingTouchNorm = null;
        _mirrorActivePointerId = null;
      }
      if (!_stylusDetected || _activeInputKind != 'S Pen') {
        setState(() {
          _stylusDetected = true;
          _activeInputKind = 'S Pen';
        });
      }
    } else if (isTouch) {
      if (_inputMode == CanvasInputMode.spenOnly) {
        // Clean up if mode switched while touching
        if (action == 'up' || action == 'cancel') _mirrorTouchPointers.remove(evt.pointer);
        return;
      }
      if (_inputMode == CanvasInputMode.auto) {
        // Time-windowed proximity palm rejection: ignore finger only while S Pen is active/hovering or within 700ms
        if (now - _lastStylusEventMs < 700) {
          if (action == 'up' || action == 'cancel') _mirrorTouchPointers.remove(evt.pointer);
          return;
        }
        // Reject large palm contact patches on touch-down
        if (action == 'down' && evt.radiusMajor > 22.0) {
          return;
        }
      }
      if (action == 'down' && _activeInputKind != 'Finger') {
        setState(() => _activeInputKind = 'Finger');
      }
    }
    if (fittedRect.width <= 1 || fittedRect.height <= 1) return;

    final nx = ((evt.localPosition.dx - fittedRect.left) / fittedRect.width).clamp(0.0, 1.0);
    final ny = ((evt.localPosition.dy - fittedRect.top) / fittedRect.height).clamp(0.0, 1.0);
    final norm = Offset(nx, ny);
    final pressure = (evt.pressureMax > evt.pressureMin)
        ? ((evt.pressure - evt.pressureMin) / (evt.pressureMax - evt.pressureMin)).clamp(0.0, 1.0)
        : 0.65;
    final tiltDeg = (evt.tilt * 180.0 / math.pi).clamp(0.0, 90.0);
    final barrel = (evt.buttons & kSecondaryStylusButton) != 0 ||
        (evt.buttons & kPrimaryStylusButton) != 0 ||
        (evt.buttons & kSecondaryMouseButton) != 0;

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

    // Live Mirror mode -> Stylus direct control vs Smart Finger control (1-finger tap/drag, long-press right-click, 2-finger scroll)
    _mirrorLastNorm = norm;

    if (isTouch) {
      _handleMirrorTouchPointer(action, evt, norm);
      return;
    }

    // Stylus / Mouse direct control
    if (action == 'down') {
      _mirrorLeftButtonHeld = true;
    } else if (action == 'up' || action == 'cancel') {
      _mirrorLeftButtonHeld = false;
    }
    setState(() {
      _penPressure = pressure;
      _penTiltDeg = tiltDeg;
      _penActive = action != 'up' && action != 'cancel';
    });
    widget.conn.sendSpenEvent(
      action: action == 'cancel' ? 'up' : action,
      x: nx,
      y: ny,
      hwnd: _selectedHwnd,
      pressure: pressure,
      tiltDeg: tiltDeg,
      barrel: barrel,
    );
  }

  void _handleMirrorTouchPointer(String action, PointerEvent evt, Offset norm) {
    if (action == 'hover') return;

    if (action == 'down') {
      _mirrorTouchPointers[evt.pointer] = evt.localPosition;
    } else if (action == 'move') {
      _mirrorTouchPointers[evt.pointer] = evt.localPosition;
    } else if (action == 'up' || action == 'cancel') {
      _mirrorTouchPointers.remove(evt.pointer);
    }

    // 2-Finger Scroll on Mirror canvas
    if (_mirrorTouchPointers.length >= 2) {
      _mirrorLongPressTimer?.cancel();
      _mirrorLongPressTimer = null;
      if (_palmBufferTimer != null) {
        _palmBufferTimer?.cancel();
        _palmBufferTimer = null;
        _pendingTouchNorm = null;
      }
      if (_mirrorLeftButtonHeld) {
        widget.conn.sendSpenEvent(
          action: 'up',
          x: _mirrorLastNorm.dx,
          y: _mirrorLastNorm.dy,
          hwnd: _selectedHwnd,
          pressure: 0.0,
        );
        _mirrorLeftButtonHeld = false;
      }
      final pts = _mirrorTouchPointers.values.toList();
      final mid = Offset((pts[0].dx + pts[1].dx) * 0.5, (pts[0].dy + pts[1].dy) * 0.5);
      if (!_mirrorTwoFingerScroll) {
        _mirrorTwoFingerScroll = true;
        _mirrorLastScrollPos = mid;
      } else if (action == 'move' && _mirrorLastScrollPos != null) {
        final dy = ((mid.dy - _mirrorLastScrollPos!.dy) * 6.0).round();
        final dx = ((mid.dx - _mirrorLastScrollPos!.dx) * 5.0).round();
        if (dy.abs() > 1 || dx.abs() > 1) {
          _mirrorLastScrollPos = mid;
          widget.conn.sendTrackpadEvent({'action': 'scroll', 'dy': dy, 'dx': dx});
        }
      }
      return;
    }

    if (_mirrorTwoFingerScroll) {
      if (_mirrorTouchPointers.isEmpty) {
        _mirrorTwoFingerScroll = false;
        _mirrorLastScrollPos = null;
        _mirrorActivePointerId = null;
      }
      return;
    }

    // Single-Finger direct tap, drag & 450ms long-press right-click
    if (action == 'down') {
      if (_mirrorActivePointerId != null && _mirrorActivePointerId != evt.pointer) return;
      _mirrorActivePointerId = evt.pointer;
      _mirrorDownPos = evt.localPosition;
      _mirrorLongPressed = false;

      _mirrorLongPressTimer?.cancel();
      _mirrorLongPressTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _mirrorActivePointerId != evt.pointer || _mirrorTwoFingerScroll) return;
        _mirrorLongPressed = true;
        if (_palmBufferTimer != null) {
          _palmBufferTimer?.cancel();
          _palmBufferTimer = null;
          _pendingTouchNorm = null;
        }
        if (_mirrorLeftButtonHeld) {
          widget.conn.sendSpenEvent(action: 'up', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, pressure: 0.0);
          _mirrorLeftButtonHeld = false;
        }
        widget.conn.triggerHaptic(heavy: true);
        widget.conn.sendSpenEvent(action: 'down', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, barrel: true);
        widget.conn.sendSpenEvent(action: 'up', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, barrel: true);
      });

      final now = DateTime.now().millisecondsSinceEpoch;
      final recentlyUsedPen = _inputMode == CanvasInputMode.auto && (now - _lastStylusEventMs) < 3000;
      if (recentlyUsedPen) {
        // 45ms palm-before-pen buffer: cancels if S Pen enters proximity right after palm touches
        _pendingTouchNorm = norm;
        _palmBufferTimer?.cancel();
        _palmBufferTimer = Timer(const Duration(milliseconds: 45), () {
          _palmBufferTimer = null;
          final pNorm = _pendingTouchNorm;
          _pendingTouchNorm = null;
          if (!mounted || pNorm == null || _mirrorActivePointerId != evt.pointer || _mirrorTwoFingerScroll || _mirrorLongPressed) return;
          _mirrorLeftButtonHeld = true;
          widget.conn.sendSpenEvent(action: 'down', x: pNorm.dx, y: pNorm.dy, hwnd: _selectedHwnd, pressure: 0.65);
        });
      } else {
        _mirrorLeftButtonHeld = true;
        widget.conn.sendSpenEvent(action: 'down', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, pressure: 0.65);
      }
      return;
    }

    if (evt.pointer != _mirrorActivePointerId) return;

    if (action == 'move') {
      if (_mirrorLongPressed) return;
      if (_mirrorDownPos != null && (evt.localPosition - _mirrorDownPos!).distance > 12.0) {
        _mirrorLongPressTimer?.cancel();
        _mirrorLongPressTimer = null;
      }
      // Flush buffered touch-down immediately if finger moves intentionally
      if (_palmBufferTimer != null && _pendingTouchNorm != null) {
        _palmBufferTimer?.cancel();
        _palmBufferTimer = null;
        final pNorm = _pendingTouchNorm!;
        _pendingTouchNorm = null;
        _mirrorLeftButtonHeld = true;
        widget.conn.sendSpenEvent(action: 'down', x: pNorm.dx, y: pNorm.dy, hwnd: _selectedHwnd, pressure: 0.65);
      }
      if (_mirrorLeftButtonHeld) {
        widget.conn.sendSpenEvent(action: 'move', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, pressure: 0.65);
      }
      return;
    }

    if (action == 'up' || action == 'cancel') {
      _mirrorLongPressTimer?.cancel();
      _mirrorLongPressTimer = null;
      if (_palmBufferTimer != null) {
        _palmBufferTimer?.cancel();
        _palmBufferTimer = null;
        final pNorm = _pendingTouchNorm;
        _pendingTouchNorm = null;
        // Fast tap completed within 45ms -> emit clean click
        if (action == 'up' && pNorm != null && !_mirrorLongPressed) {
          widget.conn.sendSpenEvent(action: 'down', x: pNorm.dx, y: pNorm.dy, hwnd: _selectedHwnd, pressure: 0.65);
          widget.conn.sendSpenEvent(action: 'up', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, pressure: 0.0);
        }
      } else if (_mirrorLeftButtonHeld) {
        widget.conn.sendSpenEvent(action: 'up', x: norm.dx, y: norm.dy, hwnd: _selectedHwnd, pressure: 0.0);
        _mirrorLeftButtonHeld = false;
      }
      _mirrorActivePointerId = null;
      _mirrorLongPressed = false;
      _mirrorDownPos = null;
    }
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
    _releaseMirrorPointer();
    if (m != ScreenMode.trackpad) {
      _releaseTrackpadState();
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
                          _fsPillAction(p, _inputMode.icon, _inputMode.label, _inputMode != CanvasInputMode.auto, () {
                            _cycleInputMode();
                            _kickFsHideTimer();
                          }),
                          _fsPillAction(p, Icons.zoom_in_rounded, _zoomMode ? 'Pan/Zoom' : 'Zoom', _zoomMode, () {
                            widget.conn.triggerHaptic();
                            _releaseMirrorPointer();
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
                    if (_mode == ScreenMode.liveMirror || _mode == ScreenMode.annotate) ...[
                      InkWell(
                        onTap: _cycleInputMode,
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _inputMode == CanvasInputMode.auto ? p.subtleBg : p.accentSoft,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: _inputMode == CanvasInputMode.auto ? p.border : p.accent.withValues(alpha: 0.65)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_inputMode.icon, size: 13, color: _inputMode == CanvasInputMode.auto ? p.textPrimary : p.accent),
                              const SizedBox(width: 4),
                              Text(
                                _inputMode == CanvasInputMode.auto && _activeInputKind.isNotEmpty
                                    ? 'Auto ($_activeInputKind)'
                                    : _inputMode.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _inputMode == CanvasInputMode.auto ? p.textPrimary : p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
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
                onPointerCancel: (e) => _handleCanvasPointer('cancel', e, size, fitted),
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
                  child: const SizedBox.expand(),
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
                      Text('Tablet Input Mode', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textMuted)),
                      const SizedBox(height: 6),
                      Row(
                        children: CanvasInputMode.values.map((m) {
                          final sel = _inputMode == m;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () {
                                  widget.conn.triggerHaptic();
                                  _releaseMirrorPointer();
                                  setState(() => _inputMode = m);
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
                                  child: Text(m.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? p.accent : p.textPrimary)),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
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

  void _flushTrackpadMoveNow() {
    _tpFlushTimer?.cancel();
    _tpFlushTimer = null;
    final totalX = _tpQueuedDx + _tpRemDx;
    final totalY = _tpQueuedDy + _tpRemDy;
    final intDx = totalX.truncate();
    final intDy = totalY.truncate();
    _tpRemDx = totalX - intDx;
    _tpRemDy = totalY - intDy;
    _tpQueuedDx = 0.0;
    _tpQueuedDy = 0.0;
    if (intDx != 0 || intDy != 0) {
      widget.conn.sendTrackpadEvent({'action': 'move', 'dx': intDx, 'dy': intDy});
    }
  }

  void _queueTrackpadMove(double rawDx, double rawDy) {
    _tpQueuedDx += rawDx * _trackpadSensitivity;
    _tpQueuedDy += rawDy * _trackpadSensitivity;
    _tpFlushTimer ??= Timer(const Duration(milliseconds: 16), _flushTrackpadMoveNow);
  }

  void _engageGestureDrag() {
    if (_gestureDragging) return;
    _flushTrackpadMoveNow();
    if (!_dragLock && !_leftBtnHeld) {
      widget.conn.sendTrackpadEvent({'action': 'down'});
    }
    widget.conn.triggerHaptic();
    if (mounted) {
      setState(() => _gestureDragging = true);
    } else {
      _gestureDragging = true;
    }
  }

  void _releaseGestureDrag() {
    if (!_gestureDragging) return;
    _flushTrackpadMoveNow();
    if (!_dragLock && !_leftBtnHeld) {
      widget.conn.sendTrackpadEvent({'action': 'up'});
    }
    if (mounted) {
      setState(() => _gestureDragging = false);
    } else {
      _gestureDragging = false;
    }
  }

  void _releaseTrackpadState() {
    _tpFlushTimer?.cancel();
    _tpFlushTimer = null;
    _tpDoubleTapHoldTimer?.cancel();
    _tpDoubleTapHoldTimer = null;
    if (_dragLock || _leftBtnHeld || _gestureDragging) {
      widget.conn.sendTrackpadEvent({'action': 'up'});
      _dragLock = false;
      _leftBtnHeld = false;
      _gestureDragging = false;
    }
    _tpPointers.clear();
    _tpStartPos.clear();
    _tpMaxPointers = 0;
    _tpMoved = false;
    _tpDoubleTapCandidate = false;
    _tpRemDx = 0.0;
    _tpRemDy = 0.0;
    _tpQueuedDx = 0.0;
    _tpQueuedDy = 0.0;
  }

  void _handleTrackpadDown(PointerDownEvent e) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_tpPointers.isEmpty) {
      _tpGestureStartMs = now;
      _tpMaxPointers = 1;
      _tpMoved = false;
      _tpRemDx = 0.0;
      _tpRemDy = 0.0;

      // Detect Double-Tap & Hold Drag (2nd tap within 280ms near 1st tap)
      final isQuickSecondTap = !_dragLock &&
          !_leftBtnHeld &&
          (now - _tpLastTapUpMs) < 280 &&
          _tpLastTapPos != null &&
          (e.localPosition - _tpLastTapPos!).distance < 36.0;
      _tpDoubleTapCandidate = isQuickSecondTap;
      _tpDoubleTapHoldTimer?.cancel();
      if (isQuickSecondTap) {
        _tpDoubleTapHoldTimer = Timer(const Duration(milliseconds: 140), () {
          if (mounted && _tpDoubleTapCandidate && _tpPointers.length == 1 && !_gestureDragging) {
            _engageGestureDrag();
          }
        });
      }
    }
    _tpPointers[e.pointer] = e.localPosition;
    _tpStartPos[e.pointer] = e.localPosition;
    if (_tpPointers.length > _tpMaxPointers) {
      _tpMaxPointers = _tpPointers.length;
    }
    if (_tpPointers.length >= 2) {
      _tpDoubleTapCandidate = false;
      _tpDoubleTapHoldTimer?.cancel();
      _tpDoubleTapHoldTimer = null;
    }
    // 3-Finger Drag (Mac-style): immediately hold Left Mouse Button to drag icons / select text
    if (_tpPointers.length >= 3 && !_gestureDragging) {
      _engageGestureDrag();
    }
  }

  void _handleTrackpadMove(PointerMoveEvent e) {
    final prev = _tpPointers[e.pointer];
    if (prev == null) return;
    final delta = e.localPosition - prev;
    _tpPointers[e.pointer] = e.localPosition;

    final start = _tpStartPos[e.pointer] ?? prev;
    final distFromStart = (e.localPosition - start).distance;
    if (distFromStart > 5.0) {
      _tpMoved = true;
    }

    final count = _tpPointers.length;
    if (count >= 3 || _gestureDragging) {
      // 3-Finger Drag or Double-Tap & Hold Drag -> smooth cursor drag while Left Button is held
      final div = count >= 3 ? count.toDouble() : 1.0;
      _queueTrackpadMove(delta.dx / div, delta.dy / div);
      return;
    }

    if (count == 2) {
      // 2-Finger H+V Scroll
      final dy = (delta.dy * 4.5).round();
      final dx = (delta.dx * 4.0).round();
      if (dy.abs() >= 1 || dx.abs() >= 1) {
        _tpMoved = true;
        widget.conn.sendTrackpadEvent({'action': 'scroll', 'dy': dy, 'dx': dx});
      }
      return;
    }

    // 1-Finger Move (or engage Double-Tap & Drag as soon as finger slides > 4dp)
    if (_tpDoubleTapCandidate && distFromStart > 4.0) {
      _tpDoubleTapHoldTimer?.cancel();
      _tpDoubleTapHoldTimer = null;
      _engageGestureDrag();
    }
    _queueTrackpadMove(delta.dx, delta.dy);
  }

  void _handleTrackpadUpOrCancel(PointerEvent e, {required bool isCancel}) {
    _tpPointers.remove(e.pointer);
    _tpStartPos.remove(e.pointer);

    if (_tpPointers.isNotEmpty) return;

    _tpDoubleTapHoldTimer?.cancel();
    _tpDoubleTapHoldTimer = null;
    _flushTrackpadMoveNow();

    if (_gestureDragging) {
      _releaseGestureDrag();
      _tpDoubleTapCandidate = false;
      _tpMaxPointers = 0;
      _tpMoved = false;
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsed = now - _tpGestureStartMs;
    if (!isCancel && !_tpMoved && elapsed < 300) {
      if (_tpMaxPointers == 2) {
        // 2-Finger Tap -> Right Click
        widget.conn.triggerHaptic();
        widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'right'});
      } else if (_tpMaxPointers == 1 && !_dragLock && !_leftBtnHeld) {
        // 1-Finger Tap -> Left Click (skip while Drag Lock or Left Hold is active so drag isn't dropped!)
        widget.conn.triggerHaptic();
        widget.conn.sendTrackpadEvent({'action': 'click', 'button': 'left'});
        _tpLastTapUpMs = now;
        _tpLastTapPos = e.localPosition;
      }
    }
    _tpDoubleTapCandidate = false;
    _tpMaxPointers = 0;
    _tpMoved = false;
  }

  /// Trackpad Pro: Raw Listener Multi-Touch (0ms move, Double-Tap & Drag, 3-Finger Drag, Hold-Left-Click, Sub-Pixel Smoothing)
  Widget _buildTrackpad(DeckPalette p) {
    final dragging = _isAnyTrackpadDrag;
    return Column(
      children: [
        Expanded(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handleTrackpadDown,
            onPointerMove: _handleTrackpadMove,
            onPointerUp: (e) => _handleTrackpadUpOrCancel(e, isCancel: false),
            onPointerCancel: (e) => _handleTrackpadUpOrCancel(e, isCancel: true),
            child: AnimatedContainer(
              duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: dragging ? p.accent : Colors.transparent,
                  width: dragging ? 2.0 : 0.0,
                ),
              ),
              child: GlassCard(
                palette: p,
                child: Stack(
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              dragging ? Icons.open_with_rounded : Icons.touch_app_outlined,
                              size: 36,
                              color: p.accent,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              dragging ? 'Dragging / Selecting Text...' : 'Precision Multi-Touch Trackpad',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: dragging ? p.accent : p.textPrimary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Double-tap & drag or 3-finger drag to select/move  |  2-finger scroll & right-click',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11.5, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (dragging)
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: p.accent),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.drag_indicator_rounded, size: 13, color: p.accent),
                              const SizedBox(width: 4),
                              Text(
                                _dragLock ? 'DRAG LOCK' : 'DRAGGING',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.accent),
                              ),
                            ],
                          ),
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
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  _flushTrackpadMoveNow();
                  widget.conn.triggerHaptic();
                  setState(() => _leftBtnHeld = true);
                  if (!_dragLock && !_gestureDragging) {
                    widget.conn.sendTrackpadEvent({'action': 'down'});
                  }
                },
                onPointerUp: (_) {
                  _flushTrackpadMoveNow();
                  if (_leftBtnHeld) {
                    setState(() => _leftBtnHeld = false);
                    if (!_dragLock && !_gestureDragging) {
                      widget.conn.sendTrackpadEvent({'action': 'up'});
                    }
                  }
                },
                onPointerCancel: (_) {
                  _flushTrackpadMoveNow();
                  if (_leftBtnHeld) {
                    setState(() => _leftBtnHeld = false);
                    if (!_dragLock && !_gestureDragging) {
                      widget.conn.sendTrackpadEvent({'action': 'up'});
                    }
                  }
                },
                child: AnimatedContainer(
                  duration: widget.conn.reduceMotion ? Duration.zero : const Duration(milliseconds: 140),
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _leftBtnHeld ? p.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _leftBtnHeld ? p.accent : p.border),
                  ),
                  child: Text(
                    _leftBtnHeld ? 'Left Held' : 'Left Click',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _leftBtnHeld ? p.accent : p.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    _flushTrackpadMoveNow();
                    widget.conn.triggerHaptic();
                    final next = !_dragLock;
                    setState(() => _dragLock = next);
                    if (next) {
                      if (!_leftBtnHeld && !_gestureDragging) {
                        widget.conn.sendTrackpadEvent({'action': 'down'});
                      }
                    } else {
                      if (!_leftBtnHeld && !_gestureDragging) {
                        widget.conn.sendTrackpadEvent({'action': 'up'});
                      }
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _dragLock ? p.accentSoft : null,
                    foregroundColor: _dragLock ? p.accent : p.textPrimary,
                    side: BorderSide(color: _dragLock ? p.accent : p.border),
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
                    _flushTrackpadMoveNow();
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

  bool get _hasActiveMod => _modCtrl || _modAlt || _modShift || _modWin;

  void _clearStickyMods() {
    if (!_hasActiveMod) return;
    setState(() {
      _modCtrl = false;
      _modAlt = false;
      _modShift = false;
      _modWin = false;
    });
  }

  void _sendKeyWithStickyMods(String keyName, {bool ignoreMods = false}) {
    widget.conn.triggerHaptic();
    final parts = <String>[];
    if (!ignoreMods) {
      if (_modCtrl) parts.add('ctrl');
      if (_modAlt) parts.add('alt');
      if (_modShift) parts.add('shift');
      if (_modWin) parts.add('win');
    }
    parts.add(keyName);
    widget.conn.sendCommand({'type': 'hotkey', 'combo': parts.join('+')});
    if (!ignoreMods && _hasActiveMod) _clearStickyMods();
  }

  void _sendKeyboardText() {
    final val = _kbCtrl.text;
    if (val.isEmpty) return;
    widget.conn.triggerHaptic();
    if (_hasActiveMod && val.trim().length == 1) {
      _sendKeyWithStickyMods(val.trim().toLowerCase());
    } else {
      widget.conn.sendTypedText(val);
    }
    _kbCtrl.clear();
    setState(() => _kbJustSent = true);
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _kbJustSent = false);
    });
  }

  Widget _kbChip(DeckPalette p, String label, {bool active = false, VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? p.accent.withOpacity(0.22) : p.subtleBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? p.accent : p.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: active ? p.accent : p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  /// Pro Soft Keyboard Bar: Sticky PC Modifiers + Arrows + Fn Keys + Live Voice/Text Typing
  Widget _buildKeyboardBar(DeckPalette p) {
    const navKeys = <(String, String, bool)>[
      ('Esc', 'esc', false),
      ('Tab', 'tab', false),
      ('←', 'left', false),
      ('↑', 'up', false),
      ('↓', 'down', false),
      ('→', 'right', false),
      ('Del', 'delete', false),
      ('Alt+Tab', 'alt+tab', true),
      ('Save', 'ctrl+s', true),
      ('Copy', 'ctrl+c', true),
      ('Paste', 'ctrl+v', true),
      ('Undo', 'ctrl+z', true),
      ('All', 'ctrl+a', true),
    ];
    const fnKeys = <(String, String)>[
      ('F1', 'f1'), ('F2', 'f2'), ('F3', 'f3'), ('F4', 'f4'),
      ('F5', 'f5'), ('F6', 'f6'), ('F7', 'f7'), ('F8', 'f8'),
      ('F9', 'f9'), ('F10', 'f10'), ('F11', 'f11'), ('F12', 'f12'),
      ('Home', 'home'), ('End', 'end'), ('PgUp', 'pgup'), ('PgDn', 'pgdn'), ('PrtSc', 'prtsc'),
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
              children: [
                _kbChip(p, 'Ctrl', active: _modCtrl, onTap: () { widget.conn.triggerHaptic(); setState(() => _modCtrl = !_modCtrl); }),
                _kbChip(p, 'Alt', active: _modAlt, onTap: () { widget.conn.triggerHaptic(); setState(() => _modAlt = !_modAlt); }),
                _kbChip(p, 'Shift', active: _modShift, onTap: () { widget.conn.triggerHaptic(); setState(() => _modShift = !_modShift); }),
                _kbChip(p, 'Win', active: _modWin, onTap: () { widget.conn.triggerHaptic(); setState(() => _modWin = !_modWin); }),
                _kbChip(p, 'Fn', active: _showFnRow, onTap: () { widget.conn.triggerHaptic(); setState(() => _showFnRow = !_showFnRow); }),
                _kbChip(
                  p,
                  _liveTypeMode ? 'Live ON' : 'Live',
                  active: _liveTypeMode,
                  onTap: () { widget.conn.triggerHaptic(); setState(() => _liveTypeMode = !_liveTypeMode); },
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: navKeys
                  .map((k) => _kbChip(p, k.$1, onTap: () => _sendKeyWithStickyMods(k.$2, ignoreMods: k.$3)))
                  .toList(),
            ),
          ),
          if (_showFnRow) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: fnKeys
                    .map((k) => _kbChip(p, k.$1, onTap: () => _sendKeyWithStickyMods(k.$2)))
                    .toList(),
              ),
            ),
          ],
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
                    hintText: _hasActiveMod
                        ? 'Type a key to combine with modifier...'
                        : (_liveTypeMode ? 'Live typing / voice dictation active...' : 'Type or dictate text to laptop...'),
                    hintStyle: TextStyle(color: p.textMuted, fontSize: 13),
                    border: InputBorder.none,
                  ),
                  onChanged: (val) {
                    if (val.isEmpty) return;
                    if (_hasActiveMod && val.trim().length == 1) {
                      _sendKeyWithStickyMods(val.trim().toLowerCase());
                      _kbCtrl.clear();
                    } else if (_liveTypeMode) {
                      widget.conn.sendTypedText(val);
                      _kbCtrl.clear();
                    }
                  },
                  onSubmitted: (_) => _sendKeyboardText(),
                ),
              ),
              IconButton(
                tooltip: 'Backspace',
                onPressed: () => _sendKeyWithStickyMods('backspace'),
                icon: Icon(Icons.backspace_outlined, size: 18, color: p.textMuted),
              ),
              IconButton(
                tooltip: 'Enter',
                onPressed: () => _sendKeyWithStickyMods('enter'),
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
