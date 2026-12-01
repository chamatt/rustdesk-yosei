import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/model.dart';
import '../../models/platform_model.dart';

enum YoseiDisplayMode {
  beside,
  only,
}

enum YoseiDensity {
  large, // ~1.48x logical scale (clamped to 600pt macOS Retina @2x floor; crispest & largest)
  balanced, // ~1.65x logical scale (Retina @2x comfortable workspace)
  compact, // ~1.95x logical scale (Retina @2x spacious desktop workspace)
}

extension YoseiDensityExt on YoseiDensity {
  String get key {
    switch (this) {
      case YoseiDensity.large:
        return 'large';
      case YoseiDensity.balanced:
        return 'balanced';
      case YoseiDensity.compact:
        return 'compact';
    }
  }

  String get label {
    switch (this) {
      case YoseiDensity.large:
        return 'Larger';
      case YoseiDensity.balanced:
        return 'Balanced';
      case YoseiDensity.compact:
        return 'More Space';
    }
  }

  double get scaleFactor {
    switch (this) {
      case YoseiDensity.large:
        return 1.48;
      case YoseiDensity.balanced:
        return 1.65;
      case YoseiDensity.compact:
        return 1.95;
    }
  }

  static YoseiDensity fromKey(String? raw) {
    switch (raw) {
      case 'balanced':
        return YoseiDensity.balanced;
      case 'compact':
        return YoseiDensity.compact;
      default:
        return YoseiDensity.large;
    }
  }
}

class SavedMac {
  final String name;
  final String address; // Tailscale IP, LAN IP, or RustDesk ID
  final String helperHost; // IP/hostname where yoseidesk-helper runs (port 7719)
  final int helperPort;
  final bool autoFit;

  const SavedMac({
    required this.name,
    required this.address,
    required this.helperHost,
    this.helperPort = 7719,
    this.autoFit = true,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'address': address,
        'helperHost': helperHost,
        'helperPort': helperPort,
        'autoFit': autoFit,
      };

  static SavedMac fromJson(Map<String, dynamic> map) {
    final addr = (map['address'] ?? '').toString().trim();
    final helper = (map['helperHost'] ?? addr).toString().trim();
    return SavedMac(
      name: (map['name'] ?? 'My Mac').toString(),
      address: addr,
      helperHost: helper.isEmpty ? addr : helper,
      helperPort: (map['helperPort'] is int) ? map['helperPort'] as int : 7719,
      autoFit: map['autoFit'] != false,
    );
  }
}

class HelperHealth {
  final bool online;
  final String hostname;
  final bool virtualActive;
  final int? width;
  final int? height;
  final int? displayIndex;
  final String? mode;
  final bool accessibilityGranted;
  final bool dockHidden;
  final bool autoFillWindows;

  const HelperHealth({
    required this.online,
    this.hostname = '',
    this.virtualActive = false,
    this.width,
    this.height,
    this.displayIndex,
    this.mode,
    this.accessibilityGranted = false,
    this.dockHidden = false,
    this.autoFillWindows = true,
  });
}

class MacAppItem {
  final String name;
  final String bundleId;
  final bool running;
  final bool active;
  final Uint8List? iconBytes;

  const MacAppItem({
    required this.name,
    required this.bundleId,
    required this.running,
    required this.active,
    this.iconBytes,
  });

  static MacAppItem fromJson(Map<String, dynamic> map) {
    Uint8List? icon;
    final b64 = map['iconBase64'] as String?;
    if (b64 != null && b64.isNotEmpty) {
      try {
        icon = base64Decode(b64);
      } catch (_) {}
    }
    return MacAppItem(
      name: (map['name'] ?? '').toString(),
      bundleId: (map['bundleId'] ?? '').toString(),
      running: map['running'] == true,
      active: map['active'] == true,
      iconBytes: icon,
    );
  }
}

/// Manages Yosei-style preferences, saved Macs, and live communication with
/// the `yoseidesk-helper` daemon running on macOS.
class YoseiPrefs {
  static const _kAutoFit = 'yosei-auto-fit';
  static const _kDisplayMode = 'yosei-display-mode';
  static const _kDensity = 'yosei-density';
  static const _kHelperPort = 'yosei-helper-port';
  static const _kSavedMacs = 'yosei-saved-macs';
  static const _kEdgeToEdge = 'yosei-edge-to-edge';
  static const _kHideDock = 'yosei-hide-dock';
  static const _kAutoFillWindows = 'yosei-auto-fill-windows';

  static bool get hideDock {
    final v = bind.mainGetLocalOption(key: _kHideDock);
    return v.isEmpty ? true : v == 'Y';
  }

  static Future<void> setHideDock(bool value) async {
    await bind.mainSetLocalOption(key: _kHideDock, value: value ? 'Y' : 'N');
  }

  static bool get autoFillWindows {
    final v = bind.mainGetLocalOption(key: _kAutoFillWindows);
    return v.isEmpty ? true : v == 'Y';
  }

  static Future<void> setAutoFillWindows(bool value) async {
    await bind.mainSetLocalOption(
        key: _kAutoFillWindows, value: value ? 'Y' : 'N');
  }

  static bool get autoFit {
    final v = bind.mainGetLocalOption(key: _kAutoFit);
    return v.isEmpty ? true : v == 'Y';
  }

  static Future<void> setAutoFit(bool value) async {
    await bind.mainSetLocalOption(key: _kAutoFit, value: value ? 'Y' : 'N');
  }

  static bool get edgeToEdge {
    final v = bind.mainGetLocalOption(key: _kEdgeToEdge);
    return v.isEmpty ? true : v == 'Y';
  }

  static Future<void> setEdgeToEdge(bool value) async {
    await bind.mainSetLocalOption(key: _kEdgeToEdge, value: value ? 'Y' : 'N');
  }

  static YoseiDisplayMode get displayMode {
    final v = bind.mainGetLocalOption(key: _kDisplayMode);
    return v == 'only' ? YoseiDisplayMode.only : YoseiDisplayMode.beside;
  }

  static Future<void> setDisplayMode(YoseiDisplayMode mode) async {
    await bind.mainSetLocalOption(
      key: _kDisplayMode,
      value: mode == YoseiDisplayMode.only ? 'only' : 'beside',
    );
  }

  static YoseiDensity get density {
    return YoseiDensityExt.fromKey(bind.mainGetLocalOption(key: _kDensity));
  }

  static Future<void> setDensity(YoseiDensity d) async {
    await bind.mainSetLocalOption(key: _kDensity, value: d.key);
  }

  static int get helperPort {
    final v = bind.mainGetLocalOption(key: _kHelperPort);
    return int.tryParse(v) ?? 7719;
  }

  static Future<void> setHelperPort(int port) async {
    await bind.mainSetLocalOption(key: _kHelperPort, value: port.toString());
  }

  static List<SavedMac> getSavedMacs() {
    final raw = bind.mainGetLocalOption(key: _kSavedMacs);
    if (raw.isEmpty) {
      const defaultHost = String.fromEnvironment('YOSEI_DEFAULT_MAC_HOST');
      const defaultName = String.fromEnvironment(
        'YOSEI_DEFAULT_MAC_NAME',
        defaultValue: 'My Mac',
      );
      if (defaultHost.isNotEmpty) {
        return const [
          SavedMac(
            name: defaultName,
            address: defaultHost,
            helperHost: defaultHost,
            helperPort: 7719,
            autoFit: true,
          ),
        ];
      }
      return const [];
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SavedMac.fromJson)
          .where((m) => m.address.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveMacs(List<SavedMac> macs) async {
    final raw = jsonEncode(macs.map((m) => m.toJson()).toList());
    await bind.mainSetLocalOption(key: _kSavedMacs, value: raw);
  }

  static String? resolveHelperHostForPeer(String peerId) {
    final cleaned = peerId.trim().replaceAll(' ', '');
    for (final m in getSavedMacs()) {
      if (m.address.trim() == cleaned || m.address.trim() == peerId.trim()) {
        return m.helperHost.isNotEmpty ? m.helperHost : m.address;
      }
    }
    // If peerId itself looks like an IPv4 address or .local/.ts.net hostname, use it directly.
    final isIp = RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?$').hasMatch(cleaned);
    final isHost = cleaned.contains('.');
    if (isIp) {
      return cleaned.split(':').first;
    }
    if (isHost) {
      return cleaned.split(':').first;
    }
    return null;
  }
}

class YoseiDisplayClient {
  final String host;
  final int port;
  Timer? _heartbeatTimer;
  int? activeWidth;
  int? activeHeight;
  int? activeDisplayIndex;
  bool virtualActive = false;
  bool helperReachable = false;
  bool accessibilityGranted = false;
  bool dockHidden = false;
  bool autoFillWindows = true;
  String? lastError;
  VoidCallback? onVirtualDisplayLost;

  YoseiDisplayClient({
    required this.host,
    this.port = 7719,
    this.onVirtualDisplayLost,
  });

  static Future<HelperHealth> checkHealth(String host, {int port = 7719}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/health');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 2));
      final resp = await req.close().timeout(const Duration(seconds: 2));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        return HelperHealth(
          online: json['ok'] == true,
          hostname: (json['hostname'] ?? '').toString(),
          virtualActive: json['active'] == true,
          width: json['width'] as int?,
          height: json['height'] as int?,
          displayIndex: json['displayIndex'] as int?,
          mode: json['mode'] as String?,
          accessibilityGranted: json['accessibilityGranted'] == true,
          dockHidden: json['dockHidden'] == true,
          autoFillWindows: json['autoFillWindows'] != false,
        );
      }
    } catch (_) {
      // Helper offline or unreachable
    } finally {
      client.close(force: true);
    }
    return const HelperHealth(online: false);
  }

  /// Computes a clean even-integer HiDPI logical resolution matching the
  /// device screen's exact aspect ratio and requested density preset.
  static Size computeTargetResolution(Size logicalScreenSize, YoseiDensity density) {
    final scale = density.scaleFactor;
    double rawW = logicalScreenSize.width * scale;
    double rawH = logicalScreenSize.height * scale;
    // Match yoseidesk-helper's HiDPI logical ceiling (1920 -> 3840px @2x)
    // proportionally so the exact iPhone aspect ratio is always preserved.
    const maxLogical = 1920.0;
    // macOS WindowServer enforces min(logicalWidth, logicalHeight) >= 600 for
    // usable HiDPI @2x desktop modes; stay at/above 600 so Retina @2x always engages.
    const minLogical = 600.0;
    final maxDim = rawW > rawH ? rawW : rawH;
    if (maxDim > maxLogical && maxDim > 0) {
      final k = maxLogical / maxDim;
      rawW *= k;
      rawH *= k;
    }
    final minDim = rawW < rawH ? rawW : rawH;
    if (minDim < minLogical && minDim > 0) {
      final k = minLogical / minDim;
      rawW *= k;
      rawH *= k;
    }
    final int w = ((rawW / 2).round() * 2).clamp(600, 1920);
    final int h = ((rawH / 2).round() * 2).clamp(600, 1920);
    return Size(w.toDouble(), h.toDouble());
  }

  Future<bool> activateDisplay({
    required Size logicalScreenSize,
    required YoseiDensity density,
    required YoseiDisplayMode mode,
    bool hideDock = true,
    bool autoFillWindows = true,
    int refreshRate = 60,
  }) async {
    final target = computeTargetResolution(logicalScreenSize, density);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.http('$host:$port', '/display');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 4));
      final payload = utf8.encode(jsonEncode({
        'width': target.width.toInt(),
        'height': target.height.toInt(),
        'hiDPI': true,
        'refreshRate': refreshRate,
        'mode': mode == YoseiDisplayMode.only ? 'only' : 'beside',
        'ttlSeconds': 300,
        'hideDock': hideDock,
        'autoFillWindows': autoFillWindows,
      }));
      req.headers.contentType = ContentType.json;
      req.contentLength = payload.length;
      req.add(payload);
      final resp = await req.close().timeout(const Duration(seconds: 5));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        helperReachable = true;
        virtualActive = json['active'] == true;
        activeWidth = (json['width'] as int?) ?? target.width.toInt();
        activeHeight = (json['height'] as int?) ?? target.height.toInt();
        activeDisplayIndex = json['displayIndex'] as int?;
        accessibilityGranted = json['accessibilityGranted'] == true;
        dockHidden = json['dockHidden'] == true;
        this.autoFillWindows = json['autoFillWindows'] != false;
        lastError = null;
        _startHeartbeat();
        return virtualActive;
      }
      lastError = 'HTTP ${resp.statusCode}';
    } catch (e) {
      helperReachable = false;
      lastError = e.toString();
    } finally {
      client.close(force: true);
    }
    return false;
  }

  /// Sends an immediate heartbeat to refresh the helper watchdog TTL and
  /// returns whether the virtual display is currently active on the Mac.
  Future<bool?> sendHeartbeat({int ttlSeconds = 300}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/heartbeat');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 3));
      final payload = utf8.encode(jsonEncode({'ttlSeconds': ttlSeconds}));
      req.headers.contentType = ContentType.json;
      req.contentLength = payload.length;
      req.add(payload);
      final resp = await req.close().timeout(const Duration(seconds: 3));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final isActive = json['active'] == true;
        helperReachable = true;
        virtualActive = isActive;
        if (isActive) {
          activeWidth = (json['width'] as int?) ?? activeWidth;
          activeHeight = (json['height'] as int?) ?? activeHeight;
          activeDisplayIndex = json['displayIndex'] as int?;
        }
        return isActive;
      }
    } catch (_) {
      // Ignore transient network drops; next heartbeat retries
    } finally {
      client.close(force: true);
    }
    return null;
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) async {
      final wasActive = virtualActive;
      final isActive = await sendHeartbeat(ttlSeconds: 300);
      if (wasActive && isActive == false) {
        onVirtualDisplayLost?.call();
      }
    });
  }

  /// Finds the virtual display inside RustDesk's `pi.displays` list by matching
  /// its logical or pixel dimensions (falling back to helper's reported index)
  /// and switches the active RustDesk session to it.
  Future<bool> switchRustDeskToVirtualDisplay(FFI ffi) async {
    if (!virtualActive || activeWidth == null || activeHeight == null) {
      return false;
    }
    final targetW = activeWidth!;
    final targetH = activeHeight!;

    for (var attempt = 0; attempt < 8; attempt++) {
      final displays = ffi.ffiModel.pi.displays;
      if (displays.isNotEmpty) {
        int? matchIdx;
        for (var i = 0; i < displays.length; i++) {
          final d = displays[i];
          final matchesLogical = (d.width - targetW).abs() <= 4 && (d.height - targetH).abs() <= 4;
          final matchesPixel = (d.width - targetW * 2).abs() <= 8 && (d.height - targetH * 2).abs() <= 8;
          if (matchesLogical || matchesPixel) {
            matchIdx = i;
            break;
          }
        }
        if (matchIdx == null &&
            activeDisplayIndex != null &&
            activeDisplayIndex! >= 0 &&
            activeDisplayIndex! < displays.length) {
          matchIdx = activeDisplayIndex;
        }
        if (matchIdx != null) {
          if (ffi.ffiModel.pi.currentDisplay != matchIdx) {
            await bind.sessionSwitchDisplay(
              isDesktop: false,
              sessionId: ffi.sessionId,
              value: Int32List.fromList([matchIdx]),
            );
            ffi.ffiModel.pi.currentDisplay = matchIdx;
          }
          await bind.sessionSetViewStyle(
            sessionId: ffi.sessionId,
            value: 'adaptive',
          );
          await ffi.canvasModel.updateViewStyle();
          return true;
        }
      }
      await Future.delayed(const Duration(milliseconds: 350));
    }
    return false;
  }

  Future<List<MacAppItem>> fetchApps() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/apps');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 3));
      final resp = await req.close().timeout(const Duration(seconds: 4));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final json = jsonDecode(body) as Map<String, dynamic>;
        helperReachable = true;
        accessibilityGranted = json['accessibilityGranted'] == true;
        dockHidden = json['dockHidden'] == true;
        autoFillWindows = json['autoFillWindows'] != false;
        final list = (json['apps'] as List<dynamic>? ?? const []);
        return list
            .whereType<Map<String, dynamic>>()
            .map(MacAppItem.fromJson)
            .where((a) => a.bundleId.isNotEmpty)
            .toList();
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return const [];
  }

  Future<bool> activateApp(String bundleId, {bool? fillScreen}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/apps/activate');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 3));
      final payload = utf8.encode(jsonEncode({
        'bundleId': bundleId,
        if (fillScreen != null) 'fillScreen': fillScreen,
      }));
      req.headers.contentType = ContentType.json;
      req.contentLength = payload.length;
      req.add(payload);
      final resp = await req.close().timeout(const Duration(seconds: 3));
      await resp.drain();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> fillFrontWindow() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/window/fill');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 3));
      req.contentLength = 0;
      final resp = await req.close().timeout(const Duration(seconds: 3));
      await resp.drain();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> openAccessibilitySettings() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/accessibility/open');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 3));
      req.contentLength = 0;
      final resp = await req.close().timeout(const Duration(seconds: 3));
      await resp.drain();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> teardown() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (!virtualActive) return;
    virtualActive = false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final uri = Uri.http('$host:$port', '/display');
      final req = await client.deleteUrl(uri).timeout(const Duration(seconds: 3));
      final resp = await req.close().timeout(const Duration(seconds: 3));
      await resp.drain();
    } catch (_) {
      // Watchdog on Mac helper will auto-clean if unreachable
    } finally {
      client.close(force: true);
    }
  }
}
