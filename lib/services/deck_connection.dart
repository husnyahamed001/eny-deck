import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/deck_models.dart';
import '../models/macro_models.dart';
import '../theme/deck_themes.dart';

enum DeckConnState { disconnected, connecting, connected }

class DeckConnectionService extends ChangeNotifier {
  static const _kHostsKey = 'eny_deck_hosts_v1';
  static const _kActiveHostKey = 'eny_deck_active_host_v1';
  static const _kThemeKey = 'eny_deck_theme_v1';
  static const _kUsbDirectKey = 'eny_deck_usb_direct_v1';
  static const _kDeviceIdKey = 'eny_deck_device_id_v1';
  static const _kMacrosKey = 'eny_deck_macros_v1';
  static const _kPrefsKey = 'eny_deck_app_prefs_v1';
  static const _widgetChannel = MethodChannel('com.eny.eny_deck/widget');

  final Battery _battery = Battery();

  List<DeckHostProfile> hosts = [];
  String? activeHostId;
  DeckThemeId themeId = DeckThemeId.macosDarkGlass;
  bool usbDirect = false;
  bool compactMiniMode = false;
  bool fullscreenMode = false;

  // App & Homepage Settings (Part 1 Parity)
  String customDeviceName = '';
  bool keepScreenAwake = false;
  bool hapticsEnabled = true;
  bool autoReconnect = true;
  bool reduceMotion = false;
  bool showTelemetryCard = true;
  bool showSlidersCard = true;
  bool showControlsCard = true;
  bool showMediaCard = true;
  bool showCompanionCard = true;

  DeckConnState connState = DeckConnState.disconnected;
  int? latencyMs;
  String? lastError;
  DeckSnapshot snapshot = const DeckSnapshot();
  List<DiscoveredHost> discovered = [];
  bool scanningLan = false;

  List<Map<String, dynamic>> audioSessions = [];
  List<Map<String, dynamic>> audioOutputs = [];
  List<String> syncedLyricsLines = [];
  String? activeAmbience;
  String _lastLyricsKey = '';
  MacroWorkspace macros = MacroWorkspace.defaultWorkspace();
  List<Map<String, dynamic>> openWindows = [];
  List<Map<String, dynamic>> clipboardHistory = [];
  List<Map<String, dynamic>> pocketFiles = [];
  String pocketNote = '';
  List<Map<String, dynamic>> notifications = [];
  Map<String, dynamic> audioBridgeStatus = {};

  String _deviceId = 'deck-device';
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Timer? _telemetryTimer;
  int _lastPingSentMs = 0;
  int _lastPongReceivedMs = 0;
  int _reconnectAttempts = 0;
  bool _manualDisconnect = false;

  VoidCallback? onDevicePinged;

  DeckHostProfile? get activeHost {
    if (hosts.isEmpty) return null;
    if (activeHostId == null) return hosts.first;
    return hosts.firstWhere((h) => h.id == activeHostId, orElse: () => hosts.first);
  }

  String get _platformTag {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'desktop';
  }

  String get _deviceDisplayName {
    if (customDeviceName.trim().isNotEmpty) return customDeviceName.trim();
    if (kIsWeb) return 'eNY Deck Web';
    if (Platform.isAndroid) return 'Galaxy Tab (eNY Deck)';
    if (Platform.isIOS) return 'iPhone (eNY Deck)';
    return 'eNY Deck';
  }

  void triggerHaptic({bool heavy = false}) {
    if (!hapticsEnabled) return;
    if (heavy) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    themeId = DeckThemeId.fromKey(prefs.getString(_kThemeKey));
    usbDirect = prefs.getBool(_kUsbDirectKey) ?? false;
    _deviceId = prefs.getString(_kDeviceIdKey) ??
        'deck-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    await prefs.setString(_kDeviceIdKey, _deviceId);

    final rawAppPrefs = prefs.getString(_kPrefsKey);
    if (rawAppPrefs != null && rawAppPrefs.isNotEmpty) {
      try {
        final m = jsonDecode(rawAppPrefs) as Map<String, dynamic>;
        customDeviceName = (m['device_name'] ?? '').toString();
        keepScreenAwake = m['keep_screen_awake'] == true;
        hapticsEnabled = m['haptics_enabled'] != false;
        autoReconnect = m['auto_reconnect'] != false;
        reduceMotion = m['reduce_motion'] == true;
        showTelemetryCard = m['show_telemetry'] != false;
        showSlidersCard = m['show_sliders'] != false;
        showControlsCard = m['show_controls'] != false;
        showMediaCard = m['show_media'] != false;
        showCompanionCard = m['show_companion'] != false;
      } catch (_) {}
    }

    final rawHosts = prefs.getString(_kHostsKey);
    if (rawHosts != null && rawHosts.isNotEmpty) {
      try {
        final list = jsonDecode(rawHosts) as List;
        hosts = list
            .whereType<Map>()
            .map((e) => DeckHostProfile.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }
    final rawMacros = prefs.getString(_kMacrosKey);
    if (rawMacros != null && rawMacros.isNotEmpty) {
      try {
        macros = MacroWorkspace.fromJson(Map<String, dynamic>.from(jsonDecode(rawMacros) as Map));
      } catch (_) {}
    }
    activeHostId = prefs.getString(_kActiveHostKey);
    notifyListeners();

    if (!kIsWeb && Platform.isAndroid) {
      _widgetChannel.setMethodCallHandler((call) async {
        if (call.method == 'onWidgetAction') {
          final act = call.arguments?.toString();
          _dispatchWidgetAction(act);
        }
      });
    }

    if (activeHost != null) {
      connect(activeHost!);
    }
  }

  Map<String, dynamic> _appPrefsJson() => {
        'device_name': customDeviceName,
        'keep_screen_awake': keepScreenAwake,
        'haptics_enabled': hapticsEnabled,
        'auto_reconnect': autoReconnect,
        'reduce_motion': reduceMotion,
        'show_telemetry': showTelemetryCard,
        'show_sliders': showSlidersCard,
        'show_controls': showControlsCard,
        'show_media': showMediaCard,
        'show_companion': showCompanionCard,
      };

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHostsKey, jsonEncode(hosts.map((h) => h.toJson()).toList()));
    if (activeHostId != null) {
      await prefs.setString(_kActiveHostKey, activeHostId!);
    }
    await prefs.setString(_kThemeKey, themeId.key);
    await prefs.setBool(_kUsbDirectKey, usbDirect);
    await prefs.setString(_kPrefsKey, jsonEncode(_appPrefsJson()));
  }

  Future<void> updateAppPrefs({
    String? deviceName,
    bool? keepAwake,
    bool? haptics,
    bool? reconnect,
    bool? reduceMotion,
    bool? telemetry,
    bool? sliders,
    bool? controls,
    bool? media,
    bool? companion,
  }) async {
    if (deviceName != null) customDeviceName = deviceName.trim();
    if (keepAwake != null) keepScreenAwake = keepAwake;
    if (haptics != null) hapticsEnabled = haptics;
    if (reconnect != null) autoReconnect = reconnect;
    if (reduceMotion != null) this.reduceMotion = reduceMotion;
    if (telemetry != null) showTelemetryCard = telemetry;
    if (sliders != null) showSlidersCard = sliders;
    if (controls != null) showControlsCard = controls;
    if (media != null) showMediaCard = media;
    if (companion != null) showCompanionCard = companion;
    notifyListeners();
    await _persist();
    if (deviceName != null && connState == DeckConnState.connected) {
      _sendBatteryTelemetry();
    }
  }

  Future<void> setTheme(DeckThemeId next) async {
    themeId = next;
    notifyListeners();
    await _persist();
  }

  void toggleCompactMini() {
    compactMiniMode = !compactMiniMode;
    notifyListeners();
  }

  bool landscapeLocked = false;

  void setFullscreen(bool enabled) {
    fullscreenMode = enabled;
    if (!enabled && landscapeLocked) {
      landscapeLocked = false;
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    notifyListeners();
  }

  Future<void> setImmersiveFullscreen(bool enabled, {bool? landscape}) async {
    fullscreenMode = enabled;
    if (landscape != null) {
      landscapeLocked = enabled && landscape;
    } else if (!enabled) {
      landscapeLocked = false;
    }
    if (enabled) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (landscapeLocked) {
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    notifyListeners();
  }

  Future<void> toggleLandscapeLock() async {
    landscapeLocked = !landscapeLocked;
    if (landscapeLocked) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    notifyListeners();
  }

  Future<void> setUsbDirect(bool enabled) async {
    usbDirect = enabled;
    notifyListeners();
    await _persist();
    if (activeHost != null) {
      connect(activeHost!);
    }
  }

  Future<void> saveAndConnectHost(DeckHostProfile profile) async {
    final idx = hosts.indexWhere((h) => h.id == profile.id);
    if (idx >= 0) {
      hosts[idx] = profile;
    } else {
      hosts.add(profile);
    }
    activeHostId = profile.id;
    await _persist();
    notifyListeners();
    connect(profile);
  }

  Future<void> removeHost(String id) async {
    hosts.removeWhere((h) => h.id == id);
    if (activeHostId == id) {
      disconnect();
      activeHostId = hosts.isNotEmpty ? hosts.first.id : null;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> connect(DeckHostProfile profile) async {
    _manualDisconnect = false;
    activeHostId = profile.id;
    _cleanupSocket();
    connState = DeckConnState.connecting;
    lastError = null;
    notifyListeners();

    final url = profile.wsUrl(
      deviceId: _deviceId,
      deviceName: _deviceDisplayName,
      platform: _platformTag,
      usbDirect: usbDirect,
    );
    try {
      final ch = WebSocketChannel.connect(Uri.parse(url));
      _channel = ch;
      await ch.ready.timeout(const Duration(seconds: 5));
      if (_channel != ch || _manualDisconnect) {
        try {
          ch.sink.close();
        } catch (_) {}
        return;
      }
      _sub = ch.stream.listen(
        _handleMessage,
        onError: (err) {
          lastError = 'Connection error: $err';
          _handleDrop();
        },
        onDone: () {
          if (connState == DeckConnState.connected && !_manualDisconnect) {
            lastError ??= 'Disconnected from ${profile.name}';
          }
          _handleDrop();
        },
        cancelOnError: true,
      );
      connState = DeckConnState.connected;
      lastError = null;
      _reconnectAttempts = 0;
      _lastPongReceivedMs = DateTime.now().millisecondsSinceEpoch;
      notifyListeners();
      _startTimers();
      _sendBatteryTelemetry();
      _consumePendingWidgetAction();
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('403') || msg.contains('4401')) {
        lastError = 'Rejected by ${profile.host}:${profile.port} — invalid or missing Pair Token';
      } else if (msg.contains('TimeoutException')) {
        lastError = 'Timed out connecting to ${profile.host}:${profile.port} — check Wi-Fi & Windows Firewall (port ${profile.port})';
      } else {
        lastError = 'Could not connect to ${profile.host}:${profile.port} ($msg)';
      }
      _handleDrop();
    }
  }

  void disconnect() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _cleanupSocket();
    connState = DeckConnState.disconnected;
    latencyMs = null;
    notifyListeners();
  }

  void _cleanupSocket() {
    _heartbeatTimer?.cancel();
    _telemetryTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }

  void _handleDrop() {
    _cleanupSocket();
    if (connState != DeckConnState.disconnected) {
      connState = DeckConnState.disconnected;
      latencyMs = null;
      notifyListeners();
    }
    if (!_manualDisconnect && autoReconnect && activeHost != null) {
      const delays = [1, 2, 3, 5];
      final secs = delays[_reconnectAttempts.clamp(0, delays.length - 1)];
      _reconnectAttempts++;
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: secs), () {
        if (!_manualDisconnect && autoReconnect && activeHost != null && connState == DeckConnState.disconnected) {
          connect(activeHost!);
        }
      });
    }
  }

  void onAppPaused() {
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'release_inputs'});
    }
  }

  void onAppResumed() {
    if (_manualDisconnect || !autoReconnect || activeHost == null) return;
    _reconnectAttempts = 0;
    if (connState == DeckConnState.disconnected) {
      connect(activeHost!);
    } else if (connState == DeckConnState.connected) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_lastPongReceivedMs > 0 && now - _lastPongReceivedMs > 4500) {
        lastError = 'Refreshing connection...';
        _handleDrop();
      } else {
        _lastPingSentMs = now;
        sendCommand({'type': 'ping', 't': now});
      }
    }
  }

  void _startTimers() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (connState != DeckConnState.connected) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_lastPongReceivedMs > 0 && now - _lastPongReceivedMs > 6500) {
        lastError = 'Connection timed out — reconnecting...';
        _handleDrop();
        return;
      }
      _lastPingSentMs = now;
      sendCommand({'type': 'ping', 't': _lastPingSentMs});
    });

    _telemetryTimer?.cancel();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _sendBatteryTelemetry();
    });
  }

  Future<void> _sendBatteryTelemetry() async {
    if (connState != DeckConnState.connected) return;
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      sendCommand({
        'type': 'telemetry',
        'battery': level,
        'charging': state == BatteryState.charging || state == BatteryState.full,
        'latency_ms': latencyMs,
        'name': _deviceDisplayName,
        'platform': _platformTag,
      });
    } catch (_) {}
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final msg = jsonDecode(raw) as Map<String, dynamic>;
      final evt = (msg['event'] ?? '').toString();
      if (evt == 'pong') {
        final now = DateTime.now().millisecondsSinceEpoch;
        _lastPongReceivedMs = now;
        if (_lastPingSentMs > 0) {
          latencyMs = (now - _lastPingSentMs).clamp(0, 9999);
          notifyListeners();
        }
      } else if (evt == 'snapshot') {
        final prevTitle = snapshot.mediaTitle;
        var next = DeckSnapshot.fromJson(msg);
        final now = DateTime.now().millisecondsSinceEpoch;
        if (_optBrightness != null) {
          if (now >= _optBrightnessUntilMs || (next.brightness - _optBrightness!).abs() <= 2) {
            _optBrightness = null;
          } else {
            next = next.copyWith(brightness: _optBrightness);
          }
        }
        if (_optVolume != null) {
          if (now >= _optVolumeUntilMs || (next.volume - _optVolume!).abs() <= 2) {
            _optVolume = null;
          } else {
            next = next.copyWith(volume: _optVolume);
          }
        }
        snapshot = next;
        activeAmbience = snapshot.ambiencePreset;
        notifyListeners();
        _syncAndroidWidget();
        if (snapshot.mediaTitle.isNotEmpty && snapshot.mediaTitle != prevTitle) {
          fetchLyricsIfNeeded();
        }
      } else if (evt == 'ping') {
        onDevicePinged?.call();
      } else if (evt == 'disconnect') {
        disconnect();
      }
    } catch (_) {}
  }

  void sendCommand(Map<String, dynamic> payload) {
    if (_channel == null || connState != DeckConnState.connected) return;
    try {
      _channel!.sink.add(jsonEncode(payload));
    } catch (_) {}
  }

  int? _optBrightness;
  int _optBrightnessUntilMs = 0;
  int _lastBrightSendMs = 0;
  int? _optVolume;
  int _optVolumeUntilMs = 0;
  int _lastVolSendMs = 0;

  void setBrightness(int value, {bool live = false}) {
    final v = value.clamp(0, 100);
    final now = DateTime.now().millisecondsSinceEpoch;
    _optBrightness = v;
    _optBrightnessUntilMs = now + 1200;
    if (snapshot.brightness != v) {
      snapshot = snapshot.copyWith(brightness: v);
      notifyListeners();
    }
    if (!live || now - _lastBrightSendMs >= 80) {
      _lastBrightSendMs = now;
      sendCommand({'type': 'brightness', 'value': v});
    }
  }

  void setVolume(int value, {bool live = false}) {
    final v = value.clamp(0, 100);
    final now = DateTime.now().millisecondsSinceEpoch;
    _optVolume = v;
    _optVolumeUntilMs = now + 1200;
    if (snapshot.volume != v) {
      snapshot = snapshot.copyWith(volume: v);
      notifyListeners();
    }
    if (!live || now - _lastVolSendMs >= 80) {
      _lastVolSendMs = now;
      sendCommand({'type': 'volume', 'value': v});
    }
  }
  void mediaAction(String action) => sendCommand({'type': 'media', 'action': action});
  void toggleDesktop(String name) => sendCommand({'type': 'toggle', 'name': name});
  void launchAction(String id) => sendCommand({'type': 'launch', 'id': id});
  void powerAction(String action) => sendCommand({'type': 'power', 'action': action});
  void pingLaptop() => sendCommand({'type': 'ping_laptop'});

  void toggleAmbience(String id) {
    activeAmbience = (activeAmbience == id) ? null : id;
    notifyListeners();
    sendCommand({'type': 'ambience', 'preset': activeAmbience ?? 'off'});
  }

  Future<Map<String, dynamic>?> _httpJson(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final host = activeHost;
    if (host == null || kIsWeb) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse('${host.baseUrl(usbDirect: usbDirect)}$path');
      final req = method == 'POST' ? await client.postUrl(uri) : await client.getUrl(uri);
      if (host.token.isNotEmpty) {
        req.headers.set('X-Deck-Token', host.token);
        req.headers.set('X-ENY-Pair-Token', host.token);
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final resp = await req.close().timeout(const Duration(seconds: 4));
      final text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return null;
  }

  Future<void> refreshAudioMixer() async {
    if (activeHost == null) return;
    final results = await Future.wait([
      _httpJson('/api/audio/sessions'),
      _httpJson('/api/audio/outputs'),
    ]);
    final sessRes = results[0];
    final outRes = results[1];
    if (sessRes != null && sessRes['sessions'] is List) {
      audioSessions = (sessRes['sessions'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (outRes != null && outRes['outputs'] is List) {
      audioOutputs = (outRes['outputs'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } else if (outRes != null && outRes['devices'] is List) {
      audioOutputs = (outRes['devices'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    notifyListeners();
  }

  Future<void> setAppVolume(String app, {int? level, bool? mute}) async {
    final payload = <String, dynamic>{'app': app};
    if (level != null) {
      final v = level.clamp(0, 100);
      payload['level'] = v;
      payload['volume'] = v;
    }
    if (mute != null) payload['mute'] = mute;
    await _httpJson('/api/audio/session-volume', method: 'POST', body: payload);
    await refreshAudioMixer();
  }

  Future<void> setAudioOutput(String deviceId) async {
    if (deviceId.isEmpty) return;
    await _httpJson('/api/audio/set-output', method: 'POST', body: {'id': deviceId, 'device_id': deviceId});
    await refreshAudioMixer();
  }

  Future<void> fetchLyricsIfNeeded() async {
    final title = snapshot.mediaTitle.trim();
    final artist = snapshot.mediaArtist.trim();
    if (title.isEmpty) {
      if (syncedLyricsLines.isNotEmpty) {
        syncedLyricsLines = [];
        _lastLyricsKey = '';
        notifyListeners();
      }
      return;
    }
    final key = '$title|$artist';
    if (key == _lastLyricsKey) return;
    _lastLyricsKey = key;
    final qp = Uri(queryParameters: {'title': title, 'artist': artist}).query;
    final res = await _httpJson('/api/music/lyrics?$qp');
    if (res == null) return;
    final lines = <String>[];
    if (res['lines'] is List) {
      for (final item in res['lines'] as List) { 
        if (item is Map && item['text'] != null) {
          final t = item['text'].toString().trim();
          if (t.isNotEmpty) lines.add(t);
        } else if (item is String && item.trim().isNotEmpty) {
          lines.add(item.trim());
        }
      }
    } else if (res['plain'] is String && (res['plain'] as String).trim().isNotEmpty) {
      lines.addAll(
        (res['plain'] as String).split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).take(12),
      );
    }
    syncedLyricsLines = lines;
    notifyListeners();
  }

  void runMacroSteps(List<MacroStep> steps) {
    if (steps.isEmpty) return;
    final payload = steps.map((s) => s.toJson()).toList();
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'macro_run', 'steps': payload});
    } else {
      _httpJson('/api/deck/macros/run', method: 'POST', body: {'steps': payload});
    }
  }

  Future<void> syncMacrosFromHost() async {
    final res = await _httpJson('/api/deck/macros');
    if (res != null && res['macros'] is Map) {
      try {
        macros = MacroWorkspace.fromJson(Map<String, dynamic>.from(res['macros'] as Map));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kMacrosKey, jsonEncode(macros.toJson()));
        notifyListeners();
      } catch (_) {}
    }
  }

  Future<void> updateMacros(MacroWorkspace next) async {
    macros = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMacrosKey, jsonEncode(macros.toJson()));
    await _httpJson('/api/deck/macros', method: 'POST', body: {'macros': macros.toJson()});
  }

  Future<void> refreshOpenWindows({bool includeMinimized = true}) async {
    final q = includeMinimized ? '?include_minimized=1' : '';
    final res = await _httpJson('/api/deck/windows$q');
    if (res != null && res['windows'] is List) {
      openWindows = (res['windows'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      notifyListeners();
    }
  }

  Future<void> sendWindowAction(int hwnd, String action) async {
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'window_action', 'hwnd': hwnd, 'action': action});
    } else {
      await _httpJson('/api/deck/window/action', method: 'POST', body: {'hwnd': hwnd, 'action': action});
    }
    Future.delayed(const Duration(milliseconds: 240), () {
      refreshOpenWindows(includeMinimized: true);
    });
  }

  HttpClient? _screenHttpClient;

  /// Opens a persistent 30-60 FPS binary WebSocket screen stream (/ws/deck/screen).
  WebSocketChannel? openScreenStream({
    int hwnd = 0,
    int width = 960,
    int quality = 62,
    int fps = 30,
  }) {
    final host = activeHost;
    if (host == null) return null;
    final h = usbDirect ? '127.0.0.1' : host.host;
    final qp = Uri(queryParameters: {
      'token': host.token,
      'hwnd': '$hwnd',
      'w': '$width',
      'q': '$quality',
      'fps': '$fps',
    }).query;
    final uri = Uri.parse('ws://$h:${host.port}/ws/deck/screen?$qp');
    return WebSocketChannel.connect(uri);
  }

  Future<Uint8List?> fetchScreenFrame({int hwnd = 0, int width = 960, int quality = 62}) async {
    final host = activeHost;
    if (host == null || kIsWeb) return null;
    _screenHttpClient ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..idleTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('${host.baseUrl(usbDirect: usbDirect)}/api/deck/screen/frame?hwnd=$hwnd&w=$width&q=$quality');
      final req = await _screenHttpClient!.getUrl(uri);
      if (host.token.isNotEmpty) {
        req.headers.set('X-Deck-Token', host.token);
        req.headers.set('X-ENY-Pair-Token', host.token);
      }
      final resp = await req.close().timeout(const Duration(seconds: 3));
      if (resp.statusCode == 200) {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          builder.add(chunk);
        }
        return builder.takeBytes();
      }
    } catch (_) {
      _screenHttpClient?.close(force: true);
      _screenHttpClient = null;
    }
    return null;
  }

  void sendSpenEvent({
    required String action,
    required double x,
    required double y,
    int hwnd = 0,
    double pressure = 0.6,
    double tiltDeg = 0,
    bool barrel = false,
  }) {
    sendCommand({
      'type': 'spen',
      'action': action,
      'x': x,
      'y': y,
      'hwnd': hwnd,
      'pressure': pressure,
      'tilt': tiltDeg,
      'barrel': barrel,
    });
  }

  void sendOverlayEvent(Map<String, dynamic> payload) {
    sendCommand({'type': 'overlay', ...payload});
  }

  void sendTrackpadEvent(Map<String, dynamic> payload) {
    sendCommand({'type': 'trackpad', ...payload});
  }

  void sendTypedText(String text) {
    if (text.isEmpty) return;
    sendCommand({'type': 'type_text', 'text': text});
  }

  void presenterAction(String action) {
    sendCommand({'type': 'presenter', 'action': action});
  }

  Future<void> refreshPocketState({bool pollClipboard = true}) async {
    if (pollClipboard) {
      await _httpJson('/api/pocket/clipboard/poll');
    }
    final res = await _httpJson('/api/pocket/state');
    if (res == null) return;
    if (res['clipboard'] is List) {
      clipboardHistory = (res['clipboard'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } else if (res['history'] is List) {
      clipboardHistory = (res['history'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (res['shelf'] is List) {
      pocketFiles = (res['shelf'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (res['notes'] is String) {
      pocketNote = res['notes'] as String;
    }
    notifyListeners();
  }

  Future<String?> sharePocketFile(String filePath) async {
    if (filePath.isEmpty) return null;
    final res = await _httpJson('/api/pocket/share', method: 'POST', body: {'paths': [filePath]});
    if (res == null) return null;
    final url = (res['url'] ?? '').toString().trim();
    if (url.isNotEmpty) return url;
    final token = (res['token'] ?? '').toString().trim();
    final host = activeHost;
    if (token.isNotEmpty && host != null) {
      return '${host.baseUrl(usbDirect: usbDirect)}/api/pocket/dl/$token';
    }
    return null;
  }

  Future<void> pushClipboardToLaptop(String text) async {
    await _httpJson('/api/pocket/clipboard/copy', method: 'POST', body: {'text': text});
    await refreshPocketState(pollClipboard: false);
  }

  Future<String?> pullLatestClipboardFromLaptop() async {
    await refreshPocketState(pollClipboard: true);
    if (clipboardHistory.isEmpty) return null;
    final first = clipboardHistory.first;
    final txt = (first['text'] ?? '').toString();
    return txt.isEmpty ? null : txt;
  }

  Future<bool> openUrlOnLaptop(String url) async {
    final trimmed = url.trim();
    if (!(trimmed.startsWith('http://') || trimmed.startsWith('https://'))) {
      return false;
    }
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'open_url', 'url': trimmed});
      return true;
    }
    final res = await _httpJson('/api/deck/open-url', method: 'POST', body: {'url': trimmed});
    return res != null && res['ok'] == true;
  }

  Future<void> pinClipboardItem(String id) async {
    await _httpJson('/api/pocket/clipboard/pin', method: 'POST', body: {'id': id});
    await refreshPocketState(pollClipboard: false);
  }

  Future<void> deleteClipboardItem(String id) async {
    await _httpJson('/api/pocket/clipboard/delete', method: 'POST', body: {'id': id});
    await refreshPocketState(pollClipboard: false);
  }

  Future<void> savePocketNote(String text) async {
    pocketNote = text;
    await _httpJson('/api/pocket/notes', method: 'POST', body: {'text': text, 'notes': text});
  }

  Future<void> refreshNotifications() async {
    final res = await _httpJson('/api/deck/notifications');
    if (res != null && res['notifications'] is List) {
      notifications = (res['notifications'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      notifyListeners();
    }
  }

  Future<void> clearNotifications() async {
    await _httpJson('/api/deck/notifications/clear', method: 'POST');
    notifications = [];
    notifyListeners();
  }

  Future<void> sendNotificationToLaptop({required String title, String body = ''}) async {
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'notification', 'app': _deviceDisplayName, 'title': title, 'body': body});
    } else {
      await _httpJson(
        '/api/deck/notifications',
        method: 'POST',
        body: {'source': 'device', 'app': _deviceDisplayName, 'title': title, 'body': body},
      );
    }
    Future.delayed(const Duration(milliseconds: 300), refreshNotifications);
  }

  /// Broadcasts a standard UDP Wake-on-LAN magic packet (D3) to activeHost.macAddress.
  Future<bool> sendWakeOnLan() async {
    final mac = activeHost?.macAddress.trim() ?? '';
    if (mac.isEmpty || kIsWeb) return false;
    final hex = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.length != 12) return false;
    final macBytes = <int>[];
    for (var i = 0; i < 12; i += 2) {
      macBytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    final packet = <int>[...List.filled(6, 0xFF)];
    for (var i = 0; i < 16; i++) {
      packet.addAll(macBytes);
    }
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      sock.send(packet, InternetAddress('255.255.255.255'), 9);
      sock.send(packet, InternetAddress('255.255.255.255'), 7);
      // Also send to directed /24 subnet broadcast if host is an IPv4 address.
      final hostIp = activeHost?.host.trim() ?? '';
      final parts = hostIp.split('.');
      if (parts.length == 4 && parts.every((p) => int.tryParse(p) != null)) {
        final subnetBcast = InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255');
        sock.send(packet, subnetBcast, 9);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      sock?.close();
    }
  }

  Future<void> refreshAudioBridgeStatus() async {
    final res = await _httpJson('/api/deck/audio/status');
    if (res != null) {
      audioBridgeStatus = res;
      notifyListeners();
    }
  }

  void playSoundpad(String cueId) {
    if (cueId.isEmpty) return;
    if (connState == DeckConnState.connected) {
      sendCommand({'type': 'soundpad', 'id': cueId});
    } else {
      _httpJson('/api/deck/soundpad/play', method: 'POST', body: {'id': cueId});
    }
  }

  void setWirelessMicState({required bool active, required bool noiseGate}) {
    sendCommand({'type': 'mic_state', 'active': active, 'noise_gate': noiseGate});
  }

  Future<void> _syncAndroidWidget() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _widgetChannel.invokeMethod('updateWidget', {
        'host': activeHost?.name ?? 'eNY Deck',
        'cpu': snapshot.cpuPct.round(),
        'ram': snapshot.ramPct.round(),
        'battery': snapshot.batteryPct,
        'online': connState == DeckConnState.connected,
      });
    } catch (_) {}
  }

  void _dispatchWidgetAction(String? act) {
    if (act == 'lock') powerAction('lock');
    if (act == 'mic_mute') toggleDesktop('mic_mute');
    if (act == 'awake') toggleDesktop('awake');
    if (act == 'ping_laptop') pingLaptop();
  }

  Future<void> _consumePendingWidgetAction() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final act = await _widgetChannel.invokeMethod<String>('consumePendingAction');
      _dispatchWidgetAction(act);
    } catch (_) {}
  }

  /// Broadcasts ENY_DECK_DISCOVER over UDP 48765 to find eNY island hosts on LAN.
  Future<void> scanLanHosts() async {
    if (scanningLan || kIsWeb) return;
    scanningLan = true;
    discovered = [];
    notifyListeners();

    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      final found = <String, DiscoveredHost>{};
      sock.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = sock?.receive();
        if (dg == null) return;
        try {
          final obj = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          final name = (obj['name'] ?? dg.address.address).toString();
          final port = (obj['port'] is int) ? obj['port'] as int : 8765;
          final mac = (obj['mac'] ?? '').toString();
          final tok = (obj['token'] ?? '').toString();
          final key = '${dg.address.address}:$port';
          found[key] = DiscoveredHost(
            name: name,
            host: dg.address.address,
            port: port,
            macAddress: mac,
            token: tok,
          );
          discovered = found.values.toList();
          notifyListeners();
        } catch (_) {}
      });
      final payload = utf8.encode('ENY_DECK_DISCOVER');
      final targets = <String>{'255.255.255.255'};
      try {
        final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in ifaces) {
          for (final addr in iface.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4 && parts[0] != '127') {
              targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
            }
          }
        }
      } catch (_) {}
      for (var attempt = 0; attempt < 2; attempt++) {
        for (final t in targets) {
          try {
            sock.send(payload, InternetAddress(t), 48765);
          } catch (_) {}
        }
        await Future.delayed(Duration(milliseconds: attempt == 0 ? 400 : 1200));
      }
    } catch (_) {
    } finally {
      sock?.close();
      scanningLan = false;
      notifyListeners();
    }
  }

  /// Export saved hosts, theme, app preferences, and macros as portable JSON (E5).
  String exportProfileJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'eny-deck',
      'version': 2,
      'theme': themeId.key,
      'usb_direct': usbDirect,
      'active_host_id': activeHostId,
      'prefs': _appPrefsJson(),
      'hosts': hosts.map((h) => h.toJson()).toList(),
      'macros': macros.toJson(),
    });
  }

  /// Import profile JSON (E5) and apply immediately.
  Future<bool> importProfileJson(String rawJson) async {
    try {
      final obj = jsonDecode(rawJson) as Map<String, dynamic>;
      if (obj['app'] != 'eny-deck') return false;
      if (obj['theme'] is String) {
        themeId = DeckThemeId.fromKey(obj['theme'] as String);
      }
      if (obj['usb_direct'] is bool) {
        usbDirect = obj['usb_direct'] as bool;
      }
      if (obj['prefs'] is Map) {
        final m = Map<String, dynamic>.from(obj['prefs'] as Map);
        customDeviceName = (m['device_name'] ?? customDeviceName).toString();
        if (m['keep_screen_awake'] is bool) keepScreenAwake = m['keep_screen_awake'] as bool;
        if (m['haptics_enabled'] is bool) hapticsEnabled = m['haptics_enabled'] as bool;
        if (m['auto_reconnect'] is bool) autoReconnect = m['auto_reconnect'] as bool;
        if (m['reduce_motion'] is bool) reduceMotion = m['reduce_motion'] as bool;
        if (m['show_telemetry'] is bool) showTelemetryCard = m['show_telemetry'] as bool;
        if (m['show_sliders'] is bool) showSlidersCard = m['show_sliders'] as bool;
        if (m['show_controls'] is bool) showControlsCard = m['show_controls'] as bool;
        if (m['show_media'] is bool) showMediaCard = m['show_media'] as bool;
        if (m['show_companion'] is bool) showCompanionCard = m['show_companion'] as bool;
      }
      if (obj['hosts'] is List) {
        hosts = (obj['hosts'] as List)
            .whereType<Map>()
            .map((e) => DeckHostProfile.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      if (obj['macros'] is Map) {
        macros = MacroWorkspace.fromJson(Map<String, dynamic>.from(obj['macros'] as Map));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kMacrosKey, jsonEncode(macros.toJson()));
      }
      activeHostId = obj['active_host_id']?.toString();
      await _persist();
      notifyListeners();
      if (activeHost != null) connect(activeHost!);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _cleanupSocket();
    super.dispose();
  }
}
