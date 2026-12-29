import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/deck_connection.dart';
import '../theme/deck_themes.dart';
import '../widgets/macos_chrome.dart';
import '../widgets/motion_kit.dart';

class PocketTabView extends StatefulWidget {
  final DeckConnectionService conn;
  final DeckPalette palette;
  final bool isWide;
  final bool isCompact;

  const PocketTabView({
    super.key,
    required this.conn,
    required this.palette,
    required this.isWide,
    required this.isCompact,
  });

  @override
  State<PocketTabView> createState() => _PocketTabViewState();
}

class _PocketTabViewState extends State<PocketTabView> {
  final _noteCtrl = TextEditingController();
  final _alertCtrl = TextEditingController();
  String _lastSyncedNote = '';
  ActionButtonPhase _noteSyncPhase = ActionButtonPhase.idle;

  @override
  void initState() {
    super.initState();
    _refreshAll(forceNoteSync: true);
  }

  Future<void> _refreshAll({bool forceNoteSync = false}) async {
    await Future.wait([
      widget.conn.refreshPocketState(),
      widget.conn.refreshNotifications(),
    ]);
    if (!mounted) return;
    final remoteNote = widget.conn.pocketNote;
    if (forceNoteSync || _noteCtrl.text == _lastSyncedNote) {
      if (remoteNote.isNotEmpty || forceNoteSync) {
        _noteCtrl.text = remoteNote;
        _lastSyncedNote = remoteNote;
      }
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _alertCtrl.dispose();
    super.dispose();
  }

  Future<void> _pushClipboard() async {
    widget.conn.triggerHaptic(heavy: true);
    final data = await Clipboard.getData('text/plain');
    final txt = (data?.text ?? '').trim();
    if (txt.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device clipboard is empty'), duration: Duration(seconds: 2)),
      );
      return;
    }
    await widget.conn.pushClipboardToLaptop(txt);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied to laptop clipboard'), duration: Duration(seconds: 2)),
    );
  }

  Future<void> _pullClipboard() async {
    widget.conn.triggerHaptic();
    await widget.conn.refreshPocketState(pollClipboard: true);
    if (widget.conn.clipboardHistory.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laptop clipboard is empty'), duration: Duration(seconds: 2)),
      );
      return;
    }
    final latest = (widget.conn.clipboardHistory.first['text'] ?? '').toString();
    if (latest.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: latest));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pulled latest laptop clip to this device'), duration: Duration(seconds: 2)),
    );
  }

  void _sendAlert() {
    final txt = _alertCtrl.text.trim();
    if (txt.isEmpty) return;
    widget.conn.triggerHaptic();
    widget.conn.sendNotificationToLaptop(title: txt);
    _alertCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Alert sent to laptop island'), duration: Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conn;
    final p = widget.palette;
    final activities = c.snapshot.liveActivities;

    final clipboardCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.content_paste_rounded, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('INSTANT CLIPBOARD & HANDOFF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              IconButton(
                tooltip: 'Refresh Pocket',
                visualDensity: VisualDensity.compact,
                onPressed: _refreshAll,
                icon: Icon(Icons.refresh_rounded, size: 17, color: p.accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _pushClipboard,
                  icon: const Icon(Icons.upload_rounded, size: 16),
                  label: const Text('Push to Laptop'),
                  style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pullClipboard,
                  icon: Icon(Icons.download_rounded, size: 16, color: p.accent),
                  label: Text('Pull from Laptop', style: TextStyle(color: p.textPrimary)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (c.clipboardHistory.isEmpty)
            Text('No synced laptop clipboard items yet.', style: TextStyle(fontSize: 12, color: p.textMuted))
          else
            Column(
              children: c.clipboardHistory.take(6).map((item) {
                final id = (item['id'] ?? '').toString();
                final text = (item['text'] ?? '').toString();
                final pinned = item['pinned'] == true;
                return Dismissible(
                  key: ValueKey('clip-$id-${text.hashCode}'),
                  background: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.copy_rounded, size: 16, color: p.accent),
                        const SizedBox(width: 6),
                        Text('Copy', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.accent)),
                      ],
                    ),
                  ),
                  secondaryBackground: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.centerRight,
                    decoration: BoxDecoration(
                      color: p.danger.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Delete', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.danger)),
                        const SizedBox(width: 6),
                        Icon(Icons.delete_outline_rounded, size: 16, color: p.danger),
                      ],
                    ),
                  ),
                  confirmDismiss: (dir) async {
                    if (dir == DismissDirection.startToEnd) {
                      await Clipboard.setData(ClipboardData(text: text));
                      c.triggerHaptic();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied to device clipboard'), duration: Duration(milliseconds: 1400)),
                        );
                      }
                      return false;
                    }
                    c.triggerHaptic(heavy: true);
                    c.deleteClipboardItem(id);
                    return true;
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: p.subtleBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: pinned ? p.accent.withValues(alpha: 0.5) : p.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.textPrimary),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy to Device',
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            c.triggerHaptic();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Copied to device clipboard'), duration: Duration(milliseconds: 1400)),
                            );
                          },
                          icon: Icon(Icons.copy_rounded, size: 15, color: p.textMuted),
                        ),
                        LiquidBurstButton(
                          active: pinned,
                          activeIcon: Icons.push_pin_rounded,
                          inactiveIcon: Icons.push_pin_outlined,
                          activeColor: p.accent,
                          inactiveColor: p.textMuted,
                          size: 15,
                          reduceMotion: c.reduceMotion,
                          onTap: () {
                            c.triggerHaptic();
                            c.pinClipboardItem(id);
                          },
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => c.deleteClipboardItem(id),
                          icon: Icon(Icons.close_rounded, size: 15, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );

    final shelfAndNoteCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_shared_outlined, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('POCKET FILE SHELF & SCRATCHPAD', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            ],
          ),
          const SizedBox(height: 10),
          if (c.pocketFiles.isEmpty)
            Text('Drop files into eNY island Pocket Shelf on your laptop to access them here.', style: TextStyle(fontSize: 12, color: p.textMuted))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: c.pocketFiles.map((f) {
                final name = (f['name'] ?? f['path'] ?? 'File').toString();
                final path = (f['path'] ?? '').toString();
                return InkWell(
                  onTap: () async {
                    c.triggerHaptic();
                    final url = await c.sharePocketFile(path);
                    if (!mounted) return;
                    if (url != null) {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Download link copied for $name'), duration: const Duration(seconds: 2)),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Could not create LAN share link'), duration: Duration(seconds: 2)),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: p.subtleBg,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.insert_drive_file_outlined, size: 15, color: p.accent),
                        const SizedBox(width: 6),
                        Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                        const SizedBox(width: 5),
                        Icon(Icons.link_rounded, size: 13, color: p.textMuted),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            maxLines: 3,
            style: TextStyle(color: p.textPrimary, fontSize: 12.5),
            decoration: InputDecoration(
              hintText: 'Synced scratchpad note between tablet, iPhone, and laptop...',
              hintStyle: TextStyle(color: p.textMuted, fontSize: 12),
              filled: true,
              fillColor: p.subtleBg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: ProgressActionButton(
              label: 'Sync Note',
              icon: Icons.sync_rounded,
              phase: _noteSyncPhase,
              accent: p.accent,
              foreground: Colors.black,
              reduceMotion: c.reduceMotion,
              onPressed: () async {
                c.triggerHaptic();
                setState(() => _noteSyncPhase = ActionButtonPhase.loading);
                _lastSyncedNote = _noteCtrl.text;
                await c.savePocketNote(_noteCtrl.text);
                if (!mounted) return;
                setState(() => _noteSyncPhase = ActionButtonPhase.success);
                Future.delayed(const Duration(milliseconds: 1300), () {
                  if (mounted) setState(() => _noteSyncPhase = ActionButtonPhase.idle);
                });
              },
            ),
          ),
        ],
      ),
    );

    final aiMonitorCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.smart_toy_outlined, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('LIVE AI AGENT & BUILD MONITOR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              if (activities.isNotEmpty) ...[
                PulseBeacon(color: p.good, size: 7, active: true, reduceMotion: c.reduceMotion),
                const SizedBox(width: 6),
              ],
              OdometerNumber(
                value: activities.length,
                suffix: ' Active',
                reduceMotion: c.reduceMotion,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (activities.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.subtleBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Text(
                'Idle — eNY AI tasks, BuildForge builds, and GitHub Actions progress will stream here live.',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            )
          else
            Column(
              children: activities.map((act) {
                final title = (act['title'] ?? act['name'] ?? 'Task').toString();
                final subtitle = (act['subtitle'] ?? act['detail'] ?? '').toString();
                final status = (act['status'] ?? 'running').toString().toLowerCase();
                final pct = (act['progress'] is num) ? ((act['progress'] as num).toDouble() / 100.0).clamp(0.0, 1.0) : null;
                final badgeColor = status == 'done' || status == 'completed'
                    ? p.good
                    : (status == 'error' || status == 'failed' ? p.danger : p.accent);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.subtleBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(status.toUpperCase(), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: badgeColor)),
                          ),
                        ],
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(subtitle, style: TextStyle(fontSize: 11, color: p.textMuted)),
                      ],
                      if (pct != null) ...[
                        const SizedBox(height: 7),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 5,
                            backgroundColor: p.border,
                            valueColor: AlwaysStoppedAnimation(badgeColor),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );

    final notificationCard = GlassCard(
      palette: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notifications_none_rounded, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text('NOTIFICATION BRIDGE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
              const Spacer(),
              if (c.notifications.isNotEmpty)
                TextButton(
                  onPressed: c.clearNotifications,
                  child: Text('Clear', style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _alertCtrl,
                  style: TextStyle(color: p.textPrimary, fontSize: 12),
                  onSubmitted: (_) => _sendAlert(),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Send quick alert to laptop island...',
                    hintStyle: TextStyle(color: p.textMuted, fontSize: 11.5),
                    filled: true,
                    fillColor: p.subtleBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _sendAlert,
                style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black),
                child: const Text('Send'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (c.notifications.isEmpty)
            Text('No bridged notifications yet.', style: TextStyle(fontSize: 12, color: p.textMuted))
          else
            Column(
              children: c.notifications.take(5).map((n) {
                final app = (n['app'] ?? 'System').toString();
                final title = (n['title'] ?? '').toString();
                final body = (n['body'] ?? '').toString();
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.subtleBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$app  •  $title', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textPrimary)),
                      if (body.isNotEmpty)
                        Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.textMuted)),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );

    final host = c.activeHost;
    final findCard = GlassCard(
      palette: p,
      child: Row(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              PulseBeacon(color: p.accent, size: 18, active: host != null, reduceMotion: c.reduceMotion),
              Icon(Icons.radar_rounded, size: 20, color: p.textPrimary),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('FIND MY DEVICE & WAKE-ON-LAN', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.textMuted)),
                const SizedBox(height: 2),
                Text(
                  host != null ? '${host.name}  •  ${host.host}' : 'No laptop paired',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textPrimary),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () {
              c.triggerHaptic(heavy: true);
              c.pingLaptop();
            },
            icon: Icon(Icons.notifications_active_outlined, size: 15, color: p.accent),
            label: Text('Ping', style: TextStyle(color: p.textPrimary)),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: () async {
              c.triggerHaptic(heavy: true);
              final ok = await c.sendWakeOnLan();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(ok ? 'Wake-on-LAN magic packet broadcast on LAN' : 'Pair a host with a MAC address first'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            icon: const Icon(Icons.power_settings_new_rounded, size: 15),
            label: const Text('Wake PC'),
            style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: Colors.black),
          ),
        ],
      ),
    );

    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surfaceSolid,
      onRefresh: () => _refreshAll(forceNoteSync: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.all(widget.isCompact ? 10 : 16),
        child: widget.isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        CascadeReveal(index: 0, reduceMotion: c.reduceMotion, child: clipboardCard),
                        const SizedBox(height: 12),
                        CascadeReveal(index: 1, reduceMotion: c.reduceMotion, child: shelfAndNoteCard),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: [
                        CascadeReveal(index: 0, reduceMotion: c.reduceMotion, child: aiMonitorCard),
                        const SizedBox(height: 12),
                        CascadeReveal(index: 1, reduceMotion: c.reduceMotion, child: notificationCard),
                        const SizedBox(height: 12),
                        CascadeReveal(index: 2, reduceMotion: c.reduceMotion, child: findCard),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  CascadeReveal(index: 0, reduceMotion: c.reduceMotion, child: clipboardCard),
                  const SizedBox(height: 12),
                  CascadeReveal(index: 1, reduceMotion: c.reduceMotion, child: aiMonitorCard),
                  const SizedBox(height: 12),
                  CascadeReveal(index: 2, reduceMotion: c.reduceMotion, child: notificationCard),
                  const SizedBox(height: 12),
                  CascadeReveal(index: 3, reduceMotion: c.reduceMotion, child: shelfAndNoteCard),
                  const SizedBox(height: 12),
                  CascadeReveal(index: 4, reduceMotion: c.reduceMotion, child: findCard),
                ],
              ),
      ),
    );
  }
}
