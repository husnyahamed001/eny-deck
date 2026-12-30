import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/deck_models.dart';
import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';

class PairingAndSettingsSheet extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;

  const PairingAndSettingsSheet({
    super.key,
    required this.conn,
    required this.palette,
  });

  @override
  State<PairingAndSettingsSheet> createState() => _PairingAndSettingsSheetState();
}

class _PairingAndSettingsSheetState extends State<PairingAndSettingsSheet> {
  final _nameCtrl = TextEditingController(text: 'Windows Laptop');
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '8765');
  final _tokenCtrl = TextEditingController();
  final _macCtrl = TextEditingController();
  late final TextEditingController _deviceNameCtrl;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _deviceNameCtrl = TextEditingController(text: widget.conn.customDeviceName);
    widget.conn.scanLanHosts();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _tokenCtrl.dispose();
    _macCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() => _statusMsg = msg);
  }

  Future<void> _openQrScanner() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _QrScannerScreen(palette: DeckPalette.of(widget.conn.themeId)),
      ),
    );
    if (scanned != null && scanned.isNotEmpty) {
      await _handleQrCode(scanned);
    }
  }

  Future<void> _handleQrCode(String raw) async {
    final parsed = DeckHostProfile.parseQr(raw);
    if (parsed == null) {
      _setStatus('Invalid eNY Deck QR code');
      return;
    }
    await widget.conn.saveAndConnectHost(parsed);
    _setStatus('Paired with ${parsed.name} (${parsed.host})');
  }

  Future<void> _saveManual() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) {
      _setStatus('Enter a laptop IP address');
      return;
    }
    final port = int.tryParse(_portCtrl.text.trim()) ?? 8765;
    final profile = DeckHostProfile(
      id: '$host:$port',
      name: _nameCtrl.text.trim().isEmpty ? host : _nameCtrl.text.trim(),
      host: host,
      port: port,
      token: _tokenCtrl.text.trim(),
      macAddress: _macCtrl.text.trim(),
    );
    await widget.conn.saveAndConnectHost(profile);
    _setStatus('Connecting to ${profile.name}...');
  }

  Future<void> _exportProfile() async {
    final jsonStr = widget.conn.exportProfileJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
    _setStatus('Profile JSON copied to clipboard');
  }

  Future<void> _importProfileFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      String raw = '';
      if (f.bytes != null) {
        raw = utf8.decode(f.bytes!);
      } else if (f.path != null) {
        raw = await File(f.path!).readAsString();
      }
      final ok = await widget.conn.importProfileJson(raw);
      _setStatus(ok ? 'Profile imported successfully' : 'Invalid eNY Deck profile JSON');
    } catch (e) {
      _setStatus('Import failed: $e');
    }
  }

  Future<void> _importProfileClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final txt = data?.text ?? '';
    final ok = await widget.conn.importProfileJson(txt);
    _setStatus(ok ? 'Profile imported from clipboard' : 'Clipboard does not contain valid eNY Deck JSON');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conn;

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final p = DeckPalette.of(c.themeId);
        return Container(
          constraints: const BoxConstraints(maxHeight: 680),
          decoration: BoxDecoration(
            color: p.windowBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: p.border),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, color: p.accent, size: 20),
                    const SizedBox(width: 8),
                    Text('Settings, Hosts & Pairing', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                if (c.lastError != null && c.lastError!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.danger.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.danger.withValues(alpha: 0.55)),
                    ),
                    child: Text(c.lastError!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                  ),
                ],
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.accent.withValues(alpha: 0.45)),
                    ),
                    child: Text(_statusMsg!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                  ),
                ],
                const SizedBox(height: 14),

                // QR Scanner + USB Direct Row
                GlassCard(
                  palette: p,
                  child: Row(
                    children: [
                      ElevatedButton.icon(
                        onPressed: _openQrScanner,
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                        label: const Text('Scan eNY Deck QR'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: Colors.black,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('USB Direct', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                          const SizedBox(width: 6),
                          Switch(
                            value: c.usbDirect,
                            activeThumbColor: p.accent,
                            onChanged: (v) => c.setUsbDirect(v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // LAN Auto-Discovery (UDP 48765)
                Row(
                  children: [
                    Text('LAN Auto-Discovery', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: c.scanningLan ? null : c.scanLanHosts,
                      icon: Icon(Icons.refresh_rounded, size: 15, color: p.accent),
                      label: Text(c.scanningLan ? 'Scanning...' : 'Rescan', style: TextStyle(color: p.accent)),
                    ),
                  ],
                ),
                if (c.discovered.isEmpty)
                  Text('No hosts found yet. Make sure eNY island is running on the same Wi-Fi.', style: TextStyle(fontSize: 12, color: p.textMuted))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: c.discovered.map((d) {
                      return ActionChip(
                        avatar: Icon(Icons.laptop_mac_rounded, size: 15, color: p.accent),
                        label: Text('${d.name} (${d.host})'),
                        onPressed: () async {
                          _nameCtrl.text = d.name;
                          _hostCtrl.text = d.host;
                          _portCtrl.text = '${d.port}';
                          _macCtrl.text = d.macAddress;
                          if (d.token.isNotEmpty) {
                            _tokenCtrl.text = d.token;
                            final profile = DeckHostProfile(
                              id: '${d.host}:${d.port}',
                              name: d.name,
                              host: d.host,
                              port: d.port,
                              token: d.token,
                              macAddress: d.macAddress,
                            );
                            await widget.conn.saveAndConnectHost(profile);
                            _setStatus('Connecting to ${d.name} (${d.host})...');
                          } else {
                            _setStatus('Selected ${d.name} — enter token or scan QR to pair');
                          }
                        },
                      );
                    }).toList(),
                  ),

                const SizedBox(height: 14),

                // Multi-Host Saved Profiles (E2)
                Text('Saved Hosts (Multi-Host Switching)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                const SizedBox(height: 8),
                if (c.hosts.isEmpty)
                  Text('No saved laptops yet.', style: TextStyle(fontSize: 12, color: p.textMuted))
                else
                  Column(
                    children: c.hosts.map((h) {
                      final isActive = h.id == c.activeHostId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GlassCard(
                          palette: p,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          radius: 14,
                          child: Row(
                            children: [
                              Icon(Icons.computer_rounded, size: 18, color: isActive ? p.accent : p.textMuted),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(h.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                                    Text('${h.host}:${h.port}${h.macAddress.isNotEmpty ? ' · ${h.macAddress}' : ''}',
                                        style: TextStyle(fontSize: 11, color: p.textMuted)),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => c.connect(h),
                                child: Text(isActive && c.connState == DeckConnState.connected ? 'Active' : 'Connect'),
                              ),
                              IconButton(
                                icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.danger),
                                onPressed: () => c.removeHost(h.id),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                const SizedBox(height: 10),

                // Manual Host Form
                GlassCard(
                  palette: p,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Manual Pairing', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Laptop Name', isDense: true))),
                          const SizedBox(width: 8),
                          Expanded(child: TextField(controller: _hostCtrl, decoration: const InputDecoration(labelText: 'IP Address', isDense: true))),
                          const SizedBox(width: 8),
                          SizedBox(width: 72, child: TextField(controller: _portCtrl, decoration: const InputDecoration(labelText: 'Port', isDense: true))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _tokenCtrl, decoration: const InputDecoration(labelText: 'Pair Token', isDense: true))),
                          const SizedBox(width: 8),
                          Expanded(child: TextField(controller: _macCtrl, decoration: const InputDecoration(labelText: 'WoL MAC (optional)', isDense: true))),
                          const SizedBox(width: 10),
                          FilledButton(onPressed: _saveManual, child: const Text('Save & Connect')),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // App & Behavior Settings (Part 1 Parity)
                GlassCard(
                  palette: p,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('App & Behavior Settings', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _deviceNameCtrl,
                              decoration: const InputDecoration(labelText: 'This Device Name (shown in eNY island)', isDense: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              await c.updateAppPrefs(deviceName: _deviceNameCtrl.text);
                              _setStatus('Device name saved');
                            },
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('Keep Screen Awake', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        subtitle: Text('Prevent display sleep while docked on desk', style: TextStyle(fontSize: 11, color: p.textMuted)),
                        trailing: SquashToggle(
                          value: c.keepScreenAwake,
                          activeColor: p.accent,
                          inactiveColor: p.border,
                          reduceMotion: c.reduceMotion,
                          onChanged: (v) {
                            c.triggerHaptic();
                            c.updateAppPrefs(keepAwake: v);
                          },
                        ),
                        onTap: () {
                          c.triggerHaptic();
                          c.updateAppPrefs(keepAwake: !c.keepScreenAwake);
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('Haptic Feedback', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        trailing: SquashToggle(
                          value: c.hapticsEnabled,
                          activeColor: p.accent,
                          inactiveColor: p.border,
                          reduceMotion: c.reduceMotion,
                          onChanged: (v) => c.updateAppPrefs(haptics: v),
                        ),
                        onTap: () => c.updateAppPrefs(haptics: !c.hapticsEnabled),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('Auto-Reconnect', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        subtitle: Text('Retry connection automatically if Wi-Fi drops', style: TextStyle(fontSize: 11, color: p.textMuted)),
                        trailing: SquashToggle(
                          value: c.autoReconnect,
                          activeColor: p.accent,
                          inactiveColor: p.border,
                          reduceMotion: c.reduceMotion,
                          onChanged: (v) {
                            c.triggerHaptic();
                            c.updateAppPrefs(reconnect: v);
                          },
                        ),
                        onTap: () {
                          c.triggerHaptic();
                          c.updateAppPrefs(reconnect: !c.autoReconnect);
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text('Reduce Motion', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        subtitle: Text('Disable spring physics and micro-animations', style: TextStyle(fontSize: 11, color: p.textMuted)),
                        trailing: SquashToggle(
                          value: c.reduceMotion,
                          activeColor: p.accent,
                          inactiveColor: p.border,
                          reduceMotion: c.reduceMotion,
                          onChanged: (v) {
                            c.triggerHaptic();
                            c.updateAppPrefs(reduceMotion: v);
                          },
                        ),
                        onTap: () {
                          c.triggerHaptic();
                          c.updateAppPrefs(reduceMotion: !c.reduceMotion);
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Home Deck Card Visibility Settings (Homepage <-> Settings Parity)
                Text('Home Deck Sections', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('Telemetry'),
                      selected: c.showTelemetryCard,
                      selectedColor: p.accentSoft,
                      onSelected: (v) => c.updateAppPrefs(telemetry: v),
                    ),
                    FilterChip(
                      label: const Text('Hardware Sliders'),
                      selected: c.showSlidersCard,
                      selectedColor: p.accentSoft,
                      onSelected: (v) => c.updateAppPrefs(sliders: v),
                    ),
                    FilterChip(
                      label: const Text('Desktop Controls'),
                      selected: c.showControlsCard,
                      selectedColor: p.accentSoft,
                      onSelected: (v) => c.updateAppPrefs(controls: v),
                    ),
                    FilterChip(
                      label: const Text('Media & Ambience'),
                      selected: c.showMediaCard,
                      selectedColor: p.accentSoft,
                      onSelected: (v) => c.updateAppPrefs(media: v),
                    ),
                    FilterChip(
                      label: const Text('Desk Companion'),
                      selected: c.showCompanionCard,
                      selectedColor: p.accentSoft,
                      onSelected: (v) => c.updateAppPrefs(companion: v),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 4-Theme Switcher
                Text('Theme Switcher', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: DeckThemeId.values.map((tid) {
                    final selected = c.themeId == tid;
                    return ChoiceChip(
                      label: Text(tid.label),
                      selected: selected,
                      selectedColor: p.accentSoft,
                      onSelected: (_) => c.setTheme(tid),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 14),

                // Profile Export / Import JSON (E5)
                Text('Profile Backup (JSON)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.textPrimary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _exportProfile,
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Export JSON to Clipboard'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _importProfileClipboard,
                      icon: const Icon(Icons.paste_rounded, size: 15),
                      label: const Text('Import from Clipboard'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _importProfileFile,
                      icon: const Icon(Icons.folder_open_rounded, size: 15),
                      label: const Text('Import JSON File'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QrScannerScreen extends StatefulWidget {
  final DeckPalette palette;
  const _QrScannerScreen({required this.palette});

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  late final MobileScannerController _controller;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
      formats: const [BarcodeFormat.qrCode],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan eNY Deck QR', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: 'Switch Camera',
            icon: const Icon(Icons.cameraswitch_rounded),
            onPressed: () => _controller.switchCamera(),
          ),
          IconButton(
            tooltip: 'Toggle Flash',
            icon: const Icon(Icons.flash_on_rounded),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            fit: BoxFit.cover,
            onDetect: _onDetect,
            errorBuilder: (context, error, child) {
              final details = error.errorDetails?.message ?? error.errorCode.name;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.videocam_off_rounded, color: p.danger, size: 42),
                      const SizedBox(height: 12),
                      Text(
                        'Camera unavailable ($details)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Allow Camera permission in Android Settings, or use LAN Auto-Discovery / Manual Pairing.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _controller.start(),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Retry Camera'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.accent, width: 2.5),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
