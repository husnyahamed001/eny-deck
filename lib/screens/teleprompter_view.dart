import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';

/// Smooth scrolling Teleprompter with Horizontal Flip-Mirror Mode (D4).
class TeleprompterScreen extends StatefulWidget {
  final DeckPalette palette;
  final String initialScript;
  final DeckConnectionService? conn;

  const TeleprompterScreen({
    super.key,
    required this.palette,
    required this.initialScript,
    this.conn,
  });

  @override
  State<TeleprompterScreen> createState() => _TeleprompterScreenState();
}

class _TeleprompterScreenState extends State<TeleprompterScreen> {
  final _scrollCtrl = ScrollController();
  late final TextEditingController _scriptCtrl;
  Timer? _scrollTimer;
  bool _playing = false;
  bool _mirrorFlip = false;
  bool _editing = false;
  double _speed = 38; // px per second
  double _fontSize = 34;

  @override
  void initState() {
    super.initState();
    _scriptCtrl = TextEditingController(text: widget.initialScript);
    try {
      WakelockPlus.enable();
    } catch (_) {}
  }

  @override
  void dispose() {
    _scrollTimer?.cancel();
    _scrollCtrl.dispose();
    _scriptCtrl.dispose();
    final keepAwake = widget.conn?.keepScreenAwake == true || widget.conn?.fullscreenMode == true;
    if (!keepAwake) {
      try {
        WakelockPlus.disable();
      } catch (_) {}
    }
    super.dispose();
  }

  void _togglePlay() {
    if (widget.conn != null) {
      widget.conn!.triggerHaptic();
    } else {
      HapticFeedback.lightImpact();
    }
    setState(() => _playing = !_playing);
    _scrollTimer?.cancel();
    if (_playing) {
      _scrollTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
        if (!_scrollCtrl.hasClients) return;
        final maxExt = _scrollCtrl.position.maxScrollExtent;
        final next = _scrollCtrl.offset + (_speed * 0.032);
        if (next >= maxExt) {
          _scrollTimer?.cancel();
          if (mounted) setState(() => _playing = false);
        } else {
          _scrollCtrl.jumpTo(next);
        }
      });
    }
  }

  void _resetTop() {
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(0, duration: DeckMotion.springStandard, curve: DeckMotion.smoothCurve);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: p.windowBg,
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Exit Teleprompter',
                    onPressed: () => Navigator.of(context).pop(_scriptCtrl.text),
                    icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                  ),
                  FilledButton.icon(
                    onPressed: _togglePlay,
                    icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18),
                    label: Text(_playing ? 'Pause' : 'Scroll'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _resetTop,
                    icon: const Icon(Icons.replay_rounded, size: 16),
                    label: const Text('Top'),
                  ),
                  FilterChip(
                    selected: _mirrorFlip,
                    label: const Text('Flip-Mirror'),
                    avatar: const Icon(Icons.flip_rounded, size: 15),
                    onSelected: (v) => setState(() => _mirrorFlip = v),
                  ),
                  FilterChip(
                    selected: _editing,
                    label: const Text('Edit Script'),
                    avatar: const Icon(Icons.edit_note_rounded, size: 15),
                    onSelected: (v) => setState(() {
                      _editing = v;
                      if (v && _playing) _togglePlay();
                    }),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Speed', style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                      SizedBox(
                        width: 110,
                        child: Slider(
                          value: _speed,
                          min: 12,
                          max: 140,
                          onChanged: (v) => setState(() => _speed = v),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Size', style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                      SizedBox(
                        width: 96,
                        child: Slider(
                          value: _fontSize,
                          min: 20,
                          max: 62,
                          onChanged: (v) => setState(() => _fontSize = v),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: _editing
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: TextField(
                        controller: _scriptCtrl,
                        maxLines: null,
                        expands: true,
                        style: const TextStyle(color: Colors.white, fontSize: 18, height: 1.5),
                        decoration: InputDecoration(
                          hintText: 'Paste or write your presentation script here...',
                          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
                          border: InputBorder.none,
                        ),
                      ),
                    )
                  : Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(_mirrorFlip ? -1.0 : 1.0, 1.0, 1.0),
                      child: SingleChildScrollView(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 64),
                        child: Text(
                          _scriptCtrl.text.trim().isEmpty
                              ? 'Tap "Edit Script" to paste your speech or presentation notes.'
                              : _scriptCtrl.text,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: _fontSize,
                            fontWeight: FontWeight.w500,
                            height: 1.48,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
