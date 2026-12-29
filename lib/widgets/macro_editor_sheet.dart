import 'package:flutter/material.dart';

import '../models/macro_models.dart';
import '../theme/deck_themes.dart';
import 'motion_kit.dart';

class MacroEditorSheet extends StatefulWidget {
  final DeckPalette palette;
  final MacroTile? initialTile;
  final ValueChanged<MacroTile> onSave;
  final VoidCallback? onDelete;
  final VoidCallback? onHaptic;
  final bool reduceMotion;

  const MacroEditorSheet({
    super.key,
    required this.palette,
    this.initialTile,
    required this.onSave,
    this.onDelete,
    this.onHaptic,
    this.reduceMotion = false,
  });

  @override
  State<MacroEditorSheet> createState() => _MacroEditorSheetState();
}

class _MacroEditorSheetState extends State<MacroEditorSheet> {
  late final TextEditingController _labelCtrl;
  late String _icon;
  late String _color;
  int _triggerTab = 0; // 0 = Tap, 1 = Double-Tap, 2 = Long-Press
  String? _validationError;

  late List<MacroStep> _tapSteps;
  late List<MacroStep> _doubleSteps;
  late List<MacroStep> _longSteps;

  String _newStepType = 'hotkey';
  final _stepValueCtrl = TextEditingController(text: 'ctrl+shift+p');

  @override
  void initState() {
    super.initState();
    final t = widget.initialTile;
    _labelCtrl = TextEditingController(text: t?.label ?? 'New Macro');
    _icon = t?.icon ?? 'bolt';
    _color = t?.color ?? '#38BDF8';
    _tapSteps = List<MacroStep>.from(t?.tap ?? const []);
    _doubleSteps = List<MacroStep>.from(t?.doubleTap ?? const []);
    _longSteps = List<MacroStep>.from(t?.longPress ?? const []);
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _stepValueCtrl.dispose();
    super.dispose();
  }

  List<MacroStep> get _currentSteps {
    if (_triggerTab == 1) return _doubleSteps;
    if (_triggerTab == 2) return _longSteps;
    return _tapSteps;
  }

  void _addStep() {
    final val = _stepValueCtrl.text.trim();
    MacroStep step;
    switch (_newStepType) {
      case 'hotkey':
        if (val.isEmpty) return;
        step = MacroStep(type: 'hotkey', params: {'combo': val});
        break;
      case 'launch':
        if (val.isEmpty) return;
        step = MacroStep(type: 'launch', params: {'target': val});
        break;
      case 'delay_ms':
        final ms = int.tryParse(val) ?? 300;
        step = MacroStep(type: 'delay_ms', params: {'ms': ms.clamp(50, 5000)});
        break;
      case 'brightness':
        final b = int.tryParse(val) ?? 75;
        step = MacroStep(type: 'brightness', params: {'value': b.clamp(0, 100)});
        break;
      case 'volume':
        final v = int.tryParse(val) ?? 50;
        step = MacroStep(type: 'volume', params: {'value': v.clamp(0, 100)});
        break;
      case 'media':
        step = MacroStep(type: 'media', params: {'action': val.isEmpty ? 'play_pause' : val});
        break;
      case 'toggle':
        step = MacroStep(type: 'toggle', params: {'name': val.isEmpty ? 'awake' : val});
        break;
      case 'power':
        step = MacroStep(type: 'power', params: {'action': val.isEmpty ? 'lock' : val});
        break;
      default:
        step = const MacroStep(type: 'ping_laptop');
    }
    setState(() {
      _currentSteps.add(step);
      _validationError = null;
    });
    widget.onHaptic?.call();
  }

  void _moveStep(int idx, int delta) {
    final target = idx + delta;
    if (target < 0 || target >= _currentSteps.length) return;
    setState(() {
      final item = _currentSteps.removeAt(idx);
      _currentSteps.insert(target, item);
    });
    widget.onHaptic?.call();
  }

  String _hintForType(String t) {
    switch (t) {
      case 'hotkey':
        return 'e.g. ctrl+shift+p or win+shift+s';
      case 'launch':
        return 'e.g. code, wt.exe, or https://...';
      case 'delay_ms':
        return 'Milliseconds (e.g. 300)';
      case 'brightness':
      case 'volume':
        return '0 to 100';
      case 'media':
        return 'play_pause, next, prev';
      case 'toggle':
        return 'awake, mic_mute, desktop_icons';
      case 'power':
        return 'lock or sleep';
      case 'ping_laptop':
        return 'No value needed';
      default:
        return '';
    }
  }

  void _save() {
    final label = _labelCtrl.text.trim();
    if (label.isEmpty) {
      setState(() => _validationError = 'Enter a tile label before saving.');
      return;
    }
    if (_tapSteps.isEmpty && _doubleSteps.isEmpty && _longSteps.isEmpty) {
      setState(() => _validationError = 'Add at least one step to Tap, Double-Tap, or Hold.');
      return;
    }
    final id = widget.initialTile?.id ?? 'm-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    widget.onSave(
      MacroTile(
        id: id,
        label: label,
        icon: _icon,
        color: _color,
        tap: List<MacroStep>.from(_tapSteps),
        doubleTap: List<MacroStep>.from(_doubleSteps),
        longPress: List<MacroStep>.from(_longSteps),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accent = macroColorFromHex(_color, p.accent);

    return Container(
      constraints: const BoxConstraints(maxHeight: 680),
      decoration: BoxDecoration(
        color: p.surfaceSolid,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: p.border),
      ),
      padding: EdgeInsets.fromLTRB(18, 16, 18, MediaQuery.of(context).viewInsets.bottom + 18),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(macroIconFor(_icon), color: accent, size: 22),
                const SizedBox(width: 8),
                Text(
                  widget.initialTile == null ? 'New Macro Chain' : 'Edit Macro Chain',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textPrimary),
                ),
                const Spacer(),
                if (widget.onDelete != null)
                  HoldToConfirmButton(
                    fillColor: p.danger,
                    borderRadius: BorderRadius.circular(10),
                    reduceMotion: widget.reduceMotion,
                    onConfirmed: () {
                      widget.onDelete?.call();
                      if (mounted) Navigator.of(context).pop();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.danger.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 15, color: p.danger),
                          const SizedBox(width: 4),
                          Text('Hold to Delete', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.danger)),
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: p.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _labelCtrl,
              style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                labelText: 'Tile Label',
                labelStyle: TextStyle(color: p.textMuted),
                filled: true,
                fillColor: p.subtleBg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
              ),
            ),
            const SizedBox(height: 12),
            Text('ACCENT COLOR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.textMuted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: kMacroAccentHexes.map((hex) {
                final col = macroColorFromHex(hex, p.accent);
                final sel = _color.toUpperCase() == hex.toUpperCase();
                return GestureDetector(
                  onTap: () => setState(() => _color = hex),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(color: sel ? Colors.white : Colors.transparent, width: 2.5),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Text('VECTOR ICON', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.textMuted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kMacroIconCatalog.entries.map((e) {
                final sel = _icon == e.key;
                return InkWell(
                  onTap: () => setState(() => _icon = e.key),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: sel ? accent.withValues(alpha: 0.22) : p.subtleBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: sel ? accent : p.border),
                    ),
                    child: Icon(e.value, size: 18, color: sel ? accent : p.textMuted),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _triggerChip(p, accent, 0, 'Tap (${_tapSteps.length})'),
                const SizedBox(width: 6),
                _triggerChip(p, accent, 1, 'Double-Tap (${_doubleSteps.length})'),
                const SizedBox(width: 6),
                _triggerChip(p, accent, 2, 'Hold (${_longSteps.length})'),
              ],
            ),
            const SizedBox(height: 10),
            if (_currentSteps.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.subtleBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Text('No steps assigned to this gesture yet.', style: TextStyle(fontSize: 12, color: p.textMuted)),
              )
            else
              Column(
                children: List.generate(_currentSteps.length, (idx) {
                  final step = _currentSteps[idx];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: p.subtleBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Text('${idx + 1}.', style: TextStyle(fontWeight: FontWeight.w800, color: accent)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(step.summary, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        ),
                        if (idx > 0)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            tooltip: 'Move up',
                            onPressed: () => _moveStep(idx, -1),
                            icon: Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: p.textMuted),
                          ),
                        if (idx < _currentSteps.length - 1)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            tooltip: 'Move down',
                            onPressed: () => _moveStep(idx, 1),
                            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: p.textMuted),
                          ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          padding: EdgeInsets.zero,
                          tooltip: 'Remove step',
                          onPressed: () => setState(() => _currentSteps.removeAt(idx)),
                          icon: Icon(Icons.remove_circle_outline_rounded, size: 18, color: p.textMuted),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                DropdownButton<String>(
                  value: _newStepType,
                  dropdownColor: p.surfaceSolid,
                  style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                  items: const [
                    DropdownMenuItem(value: 'hotkey', child: Text('Hotkey')),
                    DropdownMenuItem(value: 'launch', child: Text('Launch')),
                    DropdownMenuItem(value: 'delay_ms', child: Text('Wait ms')),
                    DropdownMenuItem(value: 'brightness', child: Text('Brightness')),
                    DropdownMenuItem(value: 'volume', child: Text('Volume')),
                    DropdownMenuItem(value: 'media', child: Text('Media')),
                    DropdownMenuItem(value: 'toggle', child: Text('Toggle')),
                    DropdownMenuItem(value: 'power', child: Text('Power')),
                    DropdownMenuItem(value: 'ping_laptop', child: Text('Ping PC')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _newStepType = v;
                      if (v == 'hotkey') _stepValueCtrl.text = 'ctrl+shift+p';
                      if (v == 'launch') _stepValueCtrl.text = 'code';
                      if (v == 'delay_ms') _stepValueCtrl.text = '300';
                      if (v == 'brightness') _stepValueCtrl.text = '80';
                      if (v == 'volume') _stepValueCtrl.text = '50';
                      if (v == 'media') _stepValueCtrl.text = 'play_pause';
                      if (v == 'toggle') _stepValueCtrl.text = 'awake';
                      if (v == 'power') _stepValueCtrl.text = 'lock';
                      if (v == 'ping_laptop') _stepValueCtrl.text = '';
                    });
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _stepValueCtrl,
                    enabled: _newStepType != 'ping_laptop',
                    style: TextStyle(color: p.textPrimary, fontSize: 12.5),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _hintForType(_newStepType),
                      hintStyle: TextStyle(color: p.textMuted, fontSize: 11.5),
                      filled: true,
                      fillColor: p.subtleBg,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: _addStep,
                  style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black),
                  child: const Text('Add'),
                ),
              ],
            ),
            if (_validationError != null) ...[
              const SizedBox(height: 10),
              Text(
                _validationError!,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.danger),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save Macro'),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _triggerChip(DeckPalette p, Color accent, int idx, String label) {
    final sel = _triggerTab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _triggerTab = idx),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? accent.withValues(alpha: 0.22) : p.subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? accent : p.border),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? accent : p.textMuted),
          ),
        ),
      ),
    );
  }
}
