import 'dart:convert';

class DeckHostProfile {
  final String id;
  final String name;
  final String host;
  final int port;
  final String token;
  final String macAddress;
  final String tailscaleUrl;

  const DeckHostProfile({
    required this.id,
    required this.name,
    required this.host,
    this.port = 8765,
    required this.token,
    this.macAddress = '',
    this.tailscaleUrl = '',
  });

  String baseUrl({bool usbDirect = false}) =>
      usbDirect ? 'http://127.0.0.1:$port' : 'http://$host:$port';

  String wsUrl({
    required String deviceId,
    required String deviceName,
    required String platform,
    bool usbDirect = false,
  }) {
    final h = usbDirect ? '127.0.0.1' : host;
    final qp = Uri(queryParameters: {
      'token': token,
      'device_id': deviceId,
      'name': deviceName,
      'platform': platform,
    }).query;
    return 'ws://$h:$port/ws/deck?$qp';
  }

  DeckHostProfile copyWith({
    String? name,
    String? host,
    int? port,
    String? token,
    String? macAddress,
    String? tailscaleUrl,
  }) {
    return DeckHostProfile(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      token: token ?? this.token,
      macAddress: macAddress ?? this.macAddress,
      tailscaleUrl: tailscaleUrl ?? this.tailscaleUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'token': token,
        'mac': macAddress,
        'tailscale': tailscaleUrl,
      };

  factory DeckHostProfile.fromJson(Map<String, dynamic> j) => DeckHostProfile(
        id: (j['id'] ?? '${j['host']}:${j['port'] ?? 8765}').toString(),
        name: (j['name'] ?? 'Windows Laptop').toString(),
        host: (j['host'] ?? '127.0.0.1').toString(),
        port: (j['port'] is int) ? j['port'] as int : int.tryParse('${j['port']}') ?? 8765,
        token: (j['token'] ?? '').toString(),
        macAddress: (j['mac'] ?? '').toString(),
        tailscaleUrl: (j['tailscale'] ?? '').toString(),
      );

  /// Parses compact `enydeck://host:port?t=...&m=...&n=...` QR URI or JSON payload.
  static DeckHostProfile? parseQr(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('enydeck://')) {
      final uri = Uri.tryParse(s);
      if (uri == null || uri.host.isEmpty) return null;
      final port = uri.hasPort ? uri.port : 8765;
      final token = uri.queryParameters['t'] ?? uri.queryParameters['token'] ?? '';
      final mac = uri.queryParameters['m'] ?? uri.queryParameters['mac'] ?? '';
      final name = uri.queryParameters['n'] ?? uri.queryParameters['name'] ?? uri.host;
      return DeckHostProfile(
        id: '${uri.host}:$port',
        name: name,
        host: uri.host,
        port: port,
        token: token,
        macAddress: mac,
      );
    }
    if (s.startsWith('{')) {
      try {
        final obj = jsonDecode(s) as Map<String, dynamic>;
        final urlStr = (obj['url'] ?? '').toString();
        final uri = Uri.tryParse(urlStr);
        if (uri == null || uri.host.isEmpty) return null;
        final port = uri.hasPort ? uri.port : 8765;
        return DeckHostProfile(
          id: '${uri.host}:$port',
          name: (obj['name'] ?? uri.host).toString(),
          host: uri.host,
          port: port,
          token: (obj['token'] ?? '').toString(),
          macAddress: (obj['mac'] ?? '').toString(),
          tailscaleUrl: (obj['tailscale'] ?? '').toString(),
        );
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

class DiscoveredHost {
  final String name;
  final String host;
  final int port;
  final String macAddress;
  final String token;

  const DiscoveredHost({
    required this.name,
    required this.host,
    this.port = 8765,
    this.macAddress = '',
    this.token = '',
  });
}

class DeckSnapshot {
  final double cpuPct;
  final double ramPct;
  final int batteryPct;
  final bool batteryCharging;
  final int brightness;
  final int volume;
  final bool muted;
  final String mediaTitle;
  final String mediaArtist;
  final bool mediaPlaying;
  final String activeWindowTitle;
  final String activeWindowProcess;
  final bool awakeActive;
  final bool desktopIconsVisible;
  final bool micMuted;
  final bool islandVisible;
  final String? ambiencePreset;
  final List<Map<String, dynamic>> actions;
  final List<Map<String, dynamic>> liveActivities;

  const DeckSnapshot({
    this.cpuPct = 0,
    this.ramPct = 0,
    this.batteryPct = 0,
    this.batteryCharging = false,
    this.brightness = 50,
    this.volume = 50,
    this.muted = false,
    this.mediaTitle = '',
    this.mediaArtist = '',
    this.mediaPlaying = false,
    this.activeWindowTitle = '',
    this.activeWindowProcess = '',
    this.awakeActive = false,
    this.desktopIconsVisible = true,
    this.micMuted = false,
    this.islandVisible = true,
    this.ambiencePreset,
    this.actions = const [],
    this.liveActivities = const [],
  });

  factory DeckSnapshot.fromJson(Map<String, dynamic> j) {
    final pulse = (j['pulse'] is Map) ? Map<String, dynamic>.from(j['pulse'] as Map) : <String, dynamic>{};
    final br = (j['brightness'] is Map) ? Map<String, dynamic>.from(j['brightness'] as Map) : <String, dynamic>{};
    final vol = (j['volume'] is Map) ? Map<String, dynamic>.from(j['volume'] as Map) : <String, dynamic>{};
    final media = (j['media'] is Map) ? Map<String, dynamic>.from(j['media'] as Map) : <String, dynamic>{};
    final aw = (j['active_window'] is Map) ? Map<String, dynamic>.from(j['active_window'] as Map) : <String, dynamic>{};
    final tog = (j['toggles'] is Map) ? Map<String, dynamic>.from(j['toggles'] as Map) : <String, dynamic>{};

    double toDouble(dynamic v) => (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0.0;
    int toInt(dynamic v, [int fb = 0]) => (v is num) ? v.round() : int.tryParse('$v') ?? fb;

    final bat = pulse['battery'] is Map ? Map<String, dynamic>.from(pulse['battery'] as Map) : <String, dynamic>{};
    final amb = j['ambience']?.toString().trim();
    return DeckSnapshot(
      cpuPct: toDouble(pulse['cpu_percent'] ?? pulse['cpu']),
      ramPct: toDouble(pulse['ram_percent'] ?? pulse['ram']),
      batteryPct: toInt(bat['percent'] ?? pulse['battery_percent'], 0),
      batteryCharging: bat['plugged'] == true || bat['charging'] == true,
      brightness: toInt(br['brightness'] ?? br['level'] ?? j['brightness'], 50),
      volume: toInt(vol['volume'] ?? vol['level'] ?? j['volume'], 50),
      muted: vol['muted'] == true,
      mediaTitle: (media['title'] ?? '').toString(),
      mediaArtist: (media['artist'] ?? '').toString(),
      mediaPlaying: media['playing'] == true,
      activeWindowTitle: (aw['title'] ?? '').toString(),
      activeWindowProcess: (aw['process'] ?? '').toString(),
      awakeActive: tog['awake'] == true,
      desktopIconsVisible: tog['desktop_icons'] != false,
      micMuted: tog['mic_muted'] == true,
      islandVisible: tog['island_visible'] != false,
      ambiencePreset: (amb != null && amb.isNotEmpty && amb != 'off') ? amb : null,
      actions: (j['actions'] is List)
          ? (j['actions'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
      liveActivities: (j['live_activities'] is List)
          ? (j['live_activities'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : const [],
    );
  }

  DeckSnapshot copyWith({
    int? brightness,
    int? volume,
    bool? muted,
  }) =>
      DeckSnapshot(
        cpuPct: cpuPct,
        ramPct: ramPct,
        batteryPct: batteryPct,
        batteryCharging: batteryCharging,
        brightness: brightness ?? this.brightness,
        volume: volume ?? this.volume,
        muted: muted ?? this.muted,
        mediaTitle: mediaTitle,
        mediaArtist: mediaArtist,
        mediaPlaying: mediaPlaying,
        activeWindowTitle: activeWindowTitle,
        activeWindowProcess: activeWindowProcess,
        awakeActive: awakeActive,
        desktopIconsVisible: desktopIconsVisible,
        micMuted: micMuted,
        islandVisible: islandVisible,
        ambiencePreset: ambiencePreset,
        actions: actions,
        liveActivities: liveActivities,
      );
}
