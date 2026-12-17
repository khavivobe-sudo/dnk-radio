/// Client-side runtime integrity & HTTPS transport enforcement (v8.5 Fortress).
///
/// Designed for **zero false positives** on normal unrooted devices and official
/// `dunukha.store` APK installs while detecting genuine active release tampering:
/// - Repackaged `FLAG_DEBUGGABLE` release builds or modified package ID
/// - Actively attached JDWP / native debuggers in release mode
/// - Active Frida / Xposed / LSPosed in-process injection
/// - Cleartext HTTP or unsafe non-HTTPS API URLs in release mode
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppIntegrityReport {
  const AppIntegrityReport({
    required this.isRelease,
    required this.compromised,
    required this.blockSensitiveActions,
    this.isDebuggable = false,
    this.debuggerAttached = false,
    this.fridaDetected = false,
    this.hookFrameworkDetected = false,
    this.packageMismatch = false,
    this.packageName = '',
    this.installerPackage,
    this.reasons = const <String>[],
  });

  const AppIntegrityReport.clean({required bool isRelease})
      : this(
          isRelease: isRelease,
          compromised: false,
          blockSensitiveActions: false,
        );

  final bool isRelease;
  final bool compromised;
  final bool blockSensitiveActions;
  final bool isDebuggable;
  final bool debuggerAttached;
  final bool fridaDetected;
  final bool hookFrameworkDetected;
  final bool packageMismatch;
  final String packageName;
  final String? installerPackage;
  final List<String> reasons;

  String get userSafeMessage => blockSensitiveActions
      ? 'Phát hiện môi trường thiết bị không an toàn hoặc công cụ can thiệp ứng dụng. '
          'Vui lòng gỡ trình gỡ lỗi/proxy và tải bản DNK Radio chính thức từ dunukha.store.'
      : '';
}

class AppIntegrity {
  AppIntegrity._();

  static const String channelName = 'app.dnkradio/integrity';
  static const String expectedAndroidPackage = 'app.dnkradio';
  static const MethodChannel _channel = MethodChannel(channelName);

  static AppIntegrityReport? _cached;

  /// Validates that an API/WebSocket base URL is strictly HTTPS (or WSS) in
  /// release builds. Permits `same-origin` on Web and loopback HTTP strictly
  /// in non-release debug/test builds.
  static bool isAllowedApiBaseUrl(
    String rawUrl, {
    bool isRelease = kReleaseMode,
    bool isWeb = kIsWeb,
  }) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed == 'same-origin') return isWeb;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return false;
    }

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();

    if (scheme == 'https' || scheme == 'wss') {
      if (isRelease && _isUnsafePrivateHost(host)) return false;
      return true;
    }

    // Cleartext HTTP/WS is strictly forbidden in release builds.
    if (isRelease) return false;

    if (scheme == 'http' || scheme == 'ws') {
      return host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '10.0.2.2' ||
          host == '::1';
    }
    return false;
  }

  /// Throws a [StateError] if a release build is pointed at a non-HTTPS or
  /// private-network URL.
  static String enforceSecureBaseUrl(
    String rawUrl, {
    bool isRelease = kReleaseMode,
    bool isWeb = kIsWeb,
  }) {
    if (!isAllowedApiBaseUrl(rawUrl, isRelease: isRelease, isWeb: isWeb)) {
      throw StateError(
        'Unsafe API base URL rejected by AppIntegrity HTTPS policy.',
      );
    }
    return rawUrl.trim();
  }

  static bool _isUnsafePrivateHost(String host) {
    final clean = host
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^\[|\]$'), '')
        .replaceAll(RegExp(r'\.+$'), '');
    if (clean.isEmpty) return true;
    if (clean == 'localhost' ||
        clean.endsWith('.localhost') ||
        clean == '0.0.0.0' ||
        clean == '169.254.169.254') {
      return true;
    }
    if (clean.startsWith('0.') ||
        clean.startsWith('127.') ||
        clean.startsWith('169.254.') ||
        clean.startsWith('10.') ||
        clean.startsWith('192.168.')) {
      return true;
    }
    // CGNAT 100.64.0.0/10
    final cgnat = RegExp(r'^100\.(\d{1,3})\.').firstMatch(clean);
    if (cgnat != null) {
      final octet = int.tryParse(cgnat.group(1) ?? '') ?? -1;
      if (octet >= 64 && octet <= 127) return true;
    }
    // RFC1918 172.16.0.0/12
    final rfc1918 = RegExp(r'^172\.(\d{1,3})\.').firstMatch(clean);
    if (rfc1918 != null) {
      final octet = int.tryParse(rfc1918.group(1) ?? '') ?? -1;
      if (octet >= 16 && octet <= 31) return true;
    }
    // IPv6 loopback / unspecified / ULA (fc00::/7) / link-local (fe80::/10) / v4-mapped
    if (clean.contains(':')) {
      final zoneStripped = clean.split('%').first;
      if (zoneStripped == '::' ||
          zoneStripped == '::1' ||
          zoneStripped.startsWith('fc') ||
          zoneStripped.startsWith('fd') ||
          zoneStripped.startsWith('fe8') ||
          zoneStripped.startsWith('fe9') ||
          zoneStripped.startsWith('fea') ||
          zoneStripped.startsWith('feb') ||
          zoneStripped.startsWith('::ffff:')) {
        return true;
      }
    }
    return false;
  }

  /// Pure deterministic policy evaluator for native Android integrity telemetry.
  static AppIntegrityReport evaluateNativeSignals(
    Map<String, Object?> raw, {
    bool isRelease = kReleaseMode,
  }) {
    final isDebuggable = raw['isDebuggable'] == true;
    final debuggerAttached = raw['debuggerAttached'] == true;
    final fridaDetected = raw['fridaDetected'] == true;
    final hookDetected = raw['suspiciousHookFramework'] == true;
    final pkg = (raw['packageName'] ?? '').toString().trim();
    final installer = raw['installerPackage']?.toString();
    final packageMismatch =
        pkg.isNotEmpty && pkg != expectedAndroidPackage;

    final reasons = <String>[];
    if (isRelease) {
      if (isDebuggable) reasons.add('release_flag_debuggable');
      if (debuggerAttached) reasons.add('debugger_attached');
      if (fridaDetected) reasons.add('frida_instrumentation');
      if (hookDetected) reasons.add('hook_framework');
      if (packageMismatch) reasons.add('package_id_mismatch');
    }

    final compromised = isRelease && reasons.isNotEmpty;
    return AppIntegrityReport(
      isRelease: isRelease,
      compromised: compromised,
      blockSensitiveActions: compromised,
      isDebuggable: isDebuggable,
      debuggerAttached: debuggerAttached,
      fridaDetected: fridaDetected,
      hookFrameworkDetected: hookDetected,
      packageMismatch: packageMismatch,
      packageName: pkg,
      installerPackage: installer,
      reasons: List<String>.unmodifiable(reasons),
    );
  }

  /// Queries the native Android integrity MethodChannel (`app.dnkradio/integrity`).
  /// Safely returns a clean non-blocking report on Web, Desktop, or test hosts.
  static Future<AppIntegrityReport> check({
    bool forceRefresh = false,
    bool isRelease = kReleaseMode,
    Future<Map<String, Object?>?> Function()? nativeReader,
  }) async {
    if (!forceRefresh && _cached != null && nativeReader == null) {
      return _cached!;
    }
    if (nativeReader == null &&
        (kIsWeb || defaultTargetPlatform != TargetPlatform.android)) {
      final clean = AppIntegrityReport.clean(isRelease: isRelease);
      _cached = clean;
      return clean;
    }
    try {
      final raw = nativeReader != null
          ? await nativeReader()
          : await _channel
              .invokeMapMethod<String, Object?>('checkRuntimeIntegrity');
      if (raw == null) {
        final clean = AppIntegrityReport.clean(isRelease: isRelease);
        if (nativeReader == null) _cached = clean;
        return clean;
      }
      final report = evaluateNativeSignals(raw, isRelease: isRelease);
      if (nativeReader == null) _cached = report;
      return report;
    } on MissingPluginException {
      return AppIntegrityReport.clean(isRelease: isRelease);
    } on PlatformException {
      return AppIntegrityReport.clean(isRelease: isRelease);
    }
  }

  /// Fast gate before sensitive wallet/financial operations: returns `false`
  /// only when active release tampering or debugger injection is detected.
  static Future<bool> canProceedWithSensitiveAction({
    bool forceRefresh = false,
    bool isRelease = kReleaseMode,
    Future<Map<String, Object?>?> Function()? nativeReader,
  }) async {
    final report = await check(
      forceRefresh: forceRefresh,
      isRelease: isRelease,
      nativeReader: nativeReader,
    );
    return !report.blockSensitiveActions;
  }

  @visibleForTesting
  static void resetCacheForTest() {
    _cached = null;
  }
}
