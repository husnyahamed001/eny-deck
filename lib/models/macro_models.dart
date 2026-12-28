import 'package:flutter/material.dart';

class MacroStep {
  final String type; // hotkey, launch, delay_ms, brightness, volume, media, toggle, power, ping_laptop
  final Map<String, dynamic> params;

  const MacroStep({required this.type, this.params = const {}});

  String get summary {
    switch (type) {
      case 'hotkey':
        return 'Hotkey: ${params['combo'] ?? ''}';
      case 'launch':
        return 'Launch: ${params['target'] ?? ''}';
      case 'delay_ms':
        return 'Wait ${params['ms'] ?? 200}ms';
      case 'brightness':
        return 'Brightness ${params['value'] ?? 70}%';
      case 'volume':
        return 'Volume ${params['value'] ?? 50}%';
      case 'media':
        return 'Media: ${params['action'] ?? 'play_pause'}';
      case 'toggle':
        return 'Toggle: ${params['name'] ?? 'awake'}';
      case 'power':
        return 'Power: ${params['action'] ?? 'lock'}';
      case 'ping_laptop':
        return 'Ping Laptop';
      default:
        return type;
    }
  }

  Map<String, dynamic> toJson() => {'type': type, ...params};

  factory MacroStep.fromJson(Map<String, dynamic> j) {
    final t = (j['type'] ?? 'hotkey').toString();
    final copy = Map<String, dynamic>.from(j)..remove('type');
    return MacroStep(type: t, params: copy);
  }
}

class MacroTile {
  final String id;
  final String label;
  final String icon;
  final String color;
  final List<MacroStep> tap;
  final List<MacroStep> doubleTap;
  final List<MacroStep> longPress;

  const MacroTile({
    required this.id,
    required this.label,
    this.icon = 'bolt',
    this.color = '#38BDF8',
    this.tap = const [],
    this.doubleTap = const [],
    this.longPress = const [],
  });

  MacroTile copyWith({
    String? label,
    String? icon,
    String? color,
    List<MacroStep>? tap,
    List<MacroStep>? doubleTap,
    List<MacroStep>? longPress,
  }) {
    return MacroTile(
      id: id,
      label: label ?? this.label,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      tap: tap ?? this.tap,
      doubleTap: doubleTap ?? this.doubleTap,
      longPress: longPress ?? this.longPress,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'icon': icon,
        'color': color,
        'tap': tap.map((s) => s.toJson()).toList(),
        'double_tap': doubleTap.map((s) => s.toJson()).toList(),
        'long_press': longPress.map((s) => s.toJson()).toList(),
      };

  factory MacroTile.fromJson(Map<String, dynamic> j) {
    List<MacroStep> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw.whereType<Map>().map((e) => MacroStep.fromJson(Map<String, dynamic>.from(e))).toList();
    }

    return MacroTile(
      id: (j['id'] ?? 'm-${DateTime.now().microsecondsSinceEpoch}').toString(),
      label: (j['label'] ?? 'Macro').toString(),
      icon: (j['icon'] ?? 'bolt').toString(),
      color: (j['color'] ?? '#38BDF8').toString(),
      tap: parseList(j['tap']),
      doubleTap: parseList(j['double_tap']),
      longPress: parseList(j['long_press']),
    );
  }
}

class MacroPage {
  final String id;
  final String name;
  final List<MacroTile> tiles;

  const MacroPage({required this.id, required this.name, this.tiles = const []});

  MacroPage copyWith({String? name, List<MacroTile>? tiles}) =>
      MacroPage(id: id, name: name ?? this.name, tiles: tiles ?? this.tiles);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tiles': tiles.map((t) => t.toJson()).toList(),
      };

  factory MacroPage.fromJson(Map<String, dynamic> j) => MacroPage(
        id: (j['id'] ?? 'page-1').toString(),
        name: (j['name'] ?? 'Folder').toString(),
        tiles: (j['tiles'] is List)
            ? (j['tiles'] as List).whereType<Map>().map((e) => MacroTile.fromJson(Map<String, dynamic>.from(e))).toList()
            : const [],
      );
}

class MacroProfile {
  final String id;
  final String name;
  final List<String> processes;
  final String icon;
  final List<MacroPage> pages;

  const MacroProfile({
    required this.id,
    required this.name,
    this.processes = const [],
    this.icon = 'grid',
    this.pages = const [],
  });

  bool matchesProcess(String proc) {
    String norm(String s) {
      final low = s.trim().toLowerCase();
      return low.endsWith('.exe') ? low.substring(0, low.length - 4) : low;
    }

    final p = norm(proc);
    if (p.isEmpty || processes.isEmpty) return false;
    return processes.any((e) => norm(e) == p);
  }

  MacroProfile copyWith({String? name, List<String>? processes, String? icon, List<MacroPage>? pages}) =>
      MacroProfile(
        id: id,
        name: name ?? this.name,
        processes: processes ?? this.processes,
        icon: icon ?? this.icon,
        pages: pages ?? this.pages,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'processes': processes,
        'icon': icon,
        'pages': pages.map((p) => p.toJson()).toList(),
      };

  factory MacroProfile.fromJson(Map<String, dynamic> j) => MacroProfile(
        id: (j['id'] ?? 'prof-general').toString(),
        name: (j['name'] ?? 'General').toString(),
        processes: (j['processes'] is List)
            ? (j['processes'] as List).map((e) => e.toString()).toList()
            : const [],
        icon: (j['icon'] ?? 'grid').toString(),
        pages: (j['pages'] is List)
            ? (j['pages'] as List).whereType<Map>().map((e) => MacroPage.fromJson(Map<String, dynamic>.from(e))).toList()
            : const [],
      );
}

class MacroWorkspace {
  final int version;
  final bool autoSwitch;
  final int cols;
  final List<MacroProfile> profiles;

  const MacroWorkspace({
    this.version = 1,
    this.autoSwitch = true,
    this.cols = 4,
    this.profiles = const [],
  });

  MacroWorkspace copyWith({bool? autoSwitch, int? cols, List<MacroProfile>? profiles}) => MacroWorkspace(
        version: version,
        autoSwitch: autoSwitch ?? this.autoSwitch,
        cols: cols ?? this.cols,
        profiles: profiles ?? this.profiles,
      );

  Map<String, dynamic> toJson() => {
        'version': version,
        'auto_switch': autoSwitch,
        'cols': cols,
        'profiles': profiles.map((p) => p.toJson()).toList(),
      };

  factory MacroWorkspace.fromJson(Map<String, dynamic> j) => MacroWorkspace(
        version: (j['version'] is int) ? j['version'] as int : 1,
        autoSwitch: j['auto_switch'] != false,
        cols: (j['cols'] is int) ? (j['cols'] as int).clamp(2, 6) : 4,
        profiles: (j['profiles'] is List)
            ? (j['profiles'] as List)
                .whereType<Map>()
                .map((e) => MacroProfile.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : defaultWorkspace().profiles,
      );

  static MacroWorkspace defaultWorkspace() {
    return const MacroWorkspace(
      version: 1,
      autoSwitch: true,
      cols: 4,
      profiles: [
        MacroProfile(
          id: 'prof-general',
          name: 'General',
          icon: 'grid',
          pages: [
            MacroPage(
              id: 'page-gen-1',
              name: 'Essentials',
              tiles: [
                MacroTile(
                  id: 'm-morning-dev',
                  label: 'Morning Dev',
                  icon: 'wb_sunny',
                  color: '#38BDF8',
                  tap: [
                    MacroStep(type: 'launch', params: {'target': 'code'}),
                    MacroStep(type: 'delay_ms', params: {'ms': 350}),
                    MacroStep(type: 'launch', params: {'target': 'wt.exe'}),
                    MacroStep(type: 'brightness', params: {'value': 80}),
                  ],
                  doubleTap: [MacroStep(type: 'toggle', params: {'name': 'awake'})],
                  longPress: [MacroStep(type: 'launch', params: {'target': r'C:\My Creations'})],
                ),
                MacroTile(
                  id: 'm-snip',
                  label: 'Screenshot',
                  icon: 'screenshot',
                  color: '#A78BFA',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'win+shift+s'})],
                ),
                MacroTile(
                  id: 'm-copy-paste',
                  label: 'Copy / Paste',
                  icon: 'content_copy',
                  color: '#34D399',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+c'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+v'})],
                  longPress: [MacroStep(type: 'hotkey', params: {'combo': 'win+v'})],
                ),
                MacroTile(
                  id: 'm-undo-redo',
                  label: 'Undo / Redo',
                  icon: 'undo',
                  color: '#FBBF24',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+z'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+y'})],
                ),
                MacroTile(
                  id: 'm-split-left',
                  label: 'Snap Window',
                  icon: 'view_sidebar',
                  color: '#60A5FA',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'win+left'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'win+right'})],
                  longPress: [MacroStep(type: 'hotkey', params: {'combo': 'win+up'})],
                ),
                MacroTile(
                  id: 'm-mic-mute',
                  label: 'Mute Mic',
                  icon: 'mic_off',
                  color: '#F87171',
                  tap: [MacroStep(type: 'toggle', params: {'name': 'mic_mute'})],
                  longPress: [MacroStep(type: 'volume', params: {'value': 0})],
                ),
                MacroTile(
                  id: 'm-focus',
                  label: 'Focus Mode',
                  icon: 'do_not_disturb',
                  color: '#818CF8',
                  tap: [
                    MacroStep(type: 'toggle', params: {'name': 'awake'}),
                    MacroStep(type: 'brightness', params: {'value': 65}),
                    MacroStep(type: 'volume', params: {'value': 35}),
                  ],
                  longPress: [MacroStep(type: 'toggle', params: {'name': 'desktop_icons'})],
                ),
                MacroTile(
                  id: 'm-lock',
                  label: 'Lock PC',
                  icon: 'lock',
                  color: '#94A3B8',
                  tap: [MacroStep(type: 'power', params: {'action': 'lock'})],
                  longPress: [MacroStep(type: 'power', params: {'action': 'sleep'})],
                ),
              ],
            ),
          ],
        ),
        MacroProfile(
          id: 'prof-vscode',
          name: 'VS Code',
          processes: ['code.exe', 'code - insiders.exe'],
          icon: 'code',
          pages: [
            MacroPage(
              id: 'page-code-1',
              name: 'Coding',
              tiles: [
                MacroTile(
                  id: 'm-cmd-pal',
                  label: 'Command Palette',
                  icon: 'terminal',
                  color: '#38BDF8',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+p'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+p'})],
                ),
                MacroTile(
                  id: 'm-term',
                  label: 'Toggle Terminal',
                  icon: 'code',
                  color: '#34D399',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+backtick'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+backtick'})],
                ),
                MacroTile(
                  id: 'm-format',
                  label: 'Format & Save',
                  icon: 'auto_fix',
                  color: '#A78BFA',
                  tap: [
                    MacroStep(type: 'hotkey', params: {'combo': 'shift+alt+f'}),
                    MacroStep(type: 'delay_ms', params: {'ms': 180}),
                    MacroStep(type: 'hotkey', params: {'combo': 'ctrl+s'}),
                  ],
                ),
                MacroTile(
                  id: 'm-debug',
                  label: 'Run / Debug',
                  icon: 'play_arrow',
                  color: '#34D399',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'f5'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+f5'})],
                  longPress: [MacroStep(type: 'hotkey', params: {'combo': 'shift+f5'})],
                ),
              ],
            ),
          ],
        ),
        MacroProfile(
          id: 'prof-browser',
          name: 'Browser',
          processes: ['chrome.exe', 'msedge.exe', 'brave.exe', 'firefox.exe'],
          icon: 'public',
          pages: [
            MacroPage(
              id: 'page-web-1',
              name: 'Tabs',
              tiles: [
                MacroTile(
                  id: 'm-new-tab',
                  label: 'New Tab',
                  icon: 'add_box',
                  color: '#38BDF8',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+t'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+t'})],
                ),
                MacroTile(
                  id: 'm-close-tab',
                  label: 'Close Tab',
                  icon: 'close',
                  color: '#F87171',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+w'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+t'})],
                ),
                MacroTile(
                  id: 'm-next-tab',
                  label: 'Switch Tab',
                  icon: 'swap_horiz',
                  color: '#A78BFA',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+tab'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+tab'})],
                ),
                MacroTile(
                  id: 'm-reload',
                  label: 'Reload',
                  icon: 'refresh',
                  color: '#34D399',
                  tap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+r'})],
                  doubleTap: [MacroStep(type: 'hotkey', params: {'combo': 'ctrl+shift+r'})],
                  longPress: [MacroStep(type: 'hotkey', params: {'combo': 'f12'})],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

const Map<String, IconData> kMacroIconCatalog = {
  'bolt': Icons.bolt_rounded,
  'wb_sunny': Icons.wb_sunny_outlined,
  'screenshot': Icons.screenshot_monitor_rounded,
  'content_copy': Icons.content_copy_rounded,
  'undo': Icons.undo_rounded,
  'view_sidebar': Icons.view_sidebar_outlined,
  'mic_off': Icons.mic_off_outlined,
  'do_not_disturb': Icons.do_not_disturb_on_outlined,
  'lock': Icons.lock_outline_rounded,
  'terminal': Icons.terminal_rounded,
  'code': Icons.code_rounded,
  'auto_fix': Icons.auto_fix_high_rounded,
  'search': Icons.search_rounded,
  'play_arrow': Icons.play_arrow_rounded,
  'public': Icons.public_rounded,
  'add_box': Icons.add_box_outlined,
  'close': Icons.close_rounded,
  'swap_horiz': Icons.swap_horiz_rounded,
  'refresh': Icons.refresh_rounded,
  'movie': Icons.movie_outlined,
  'save': Icons.save_outlined,
  'grid': Icons.grid_view_rounded,
  'rocket': Icons.rocket_launch_outlined,
  'folder': Icons.folder_open_rounded,
};

const List<String> kMacroAccentHexes = [
  '#38BDF8',
  '#818CF8',
  '#A78BFA',
  '#34D399',
  '#FBBF24',
  '#F87171',
  '#60A5FA',
  '#94A3B8',
];

IconData macroIconFor(String key) => kMacroIconCatalog[key] ?? Icons.bolt_rounded;

Color macroColorFromHex(String hex, Color fallback) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}
