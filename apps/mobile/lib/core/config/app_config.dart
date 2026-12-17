import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import 'feature_flags.dart';
import 'remote_config.dart';

/// Compile-time configuration.
///
/// Everything is overridable at build time so the same source can point at a
/// local dev server, a staging VPS or production:
///
/// ```bash
/// flutter build apk --release \
///   --dart-define=BASE_API_URL=https://api.dnkradio.app \
///   --dart-define=WS_URL=wss://api.dnkradio.app/rt \
///   --dart-define=GOOGLE_SERVER_CLIENT_ID=xxx.apps.googleusercontent.com
/// ```
class AppConfig {
  const AppConfig._();

  static const String appName = 'DNK Radio';
  static const String version = '8.9.0';
  static const String buildNumber = '98';

  /// True when `--dart-define=BASE_API_URL=...` was explicitly supplied at build time.
  static const bool hasExplicitBaseApiUrl = bool.hasEnvironment('BASE_API_URL');

  /// REST base URL, e.g. `http://localhost:8080`.
  static const String baseApiUrl =
      String.fromEnvironment('BASE_API_URL', defaultValue: 'http://localhost:8080');

  /// WebSocket endpoint. `WS_URL` is the full Socket.IO URL, e.g.
  /// `ws://localhost:8080/rt` — the trailing path (`/rt`) is the *Socket.IO
  /// mount path*, not a namespace, which matches the server's `path` option.
  static const String wsUrl =
      String.fromEnvironment('WS_URL', defaultValue: 'ws://localhost:8080/rt');

  /// Origin only (`http(s)://host:port`) for the Socket.IO handshake.
  static String get socketIoOrigin {
    final uri = Uri.tryParse(wsUrl);
    if (uri == null) return 'http://localhost:8080';
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port';
  }

  /// Socket.IO mount path (`/rt`).
  static String get socketPath {
    final uri = Uri.tryParse(wsUrl);
    final path = uri?.path ?? '';
    return path.isEmpty ? '/socket.io' : path;
  }

  /// Google OAuth *server* (web) client id — required on Android for idToken.
  ///
  /// This is the compile-time value. The server may publish the same id through
  /// `GET /config` so an already-installed APK can offer Google sign-in without
  /// being rebuilt; read [effectiveGoogleServerClientId] to get whichever one
  /// actually applies.
  static const String googleServerClientId =
      String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID', defaultValue: '');

  /// Google OAuth iOS client id.
  static const String googleIosClientId =
      String.fromEnvironment('GOOGLE_IOS_CLIENT_ID', defaultValue: '');

  static String? _remoteGoogleServerClientId;

  /// The client id Google sign-in should use right now.
  ///
  /// The remote value wins because it can be corrected by an ops change; the
  /// compile-time define is the fallback so a build without a backend still
  /// behaves exactly as before.
  static String get effectiveGoogleServerClientId {
    final remote = _remoteGoogleServerClientId;
    if (remote != null && remote.isNotEmpty) return remote;
    return googleServerClientId;
  }

  /// Applies `googleClientId` from `GET /config`. Safe to call repeatedly.
  ///
  /// An empty or non-string value is ignored rather than clearing the compiled
  /// default — a missing field on an older backend must not switch Google off.
  static void applyRemoteGoogleClientId(Object? raw) {
    if (raw is! String) return;
    final value = raw.trim();
    if (value.isEmpty || value == _remoteGoogleServerClientId) return;
    _remoteGoogleServerClientId = value;
  }

  /// True when some Google config is present (compile-time or remote).
  static bool get hasGoogleClientId =>
      effectiveGoogleServerClientId.isNotEmpty || googleIosClientId.isNotEmpty;

  static bool _remoteLiveKitEnabled = false;
  static bool _remoteConfigLoaded = false;
  static Future<void>? _remoteConfigInFlight;

  /// True when `/api/v1/config` reports `features.livekit == true`.
  static bool get useLiveKit => _remoteLiveKitEnabled;

  /// Fetches and applies `/api/v1/config` once per session (deduplicated across
  /// concurrent room joins / deep links), retrying cleanly after failures.
  static Future<void> ensureRemoteConfigLoaded(
    ApiClient api,
    FeatureFlags flags, {
    Duration timeout = const Duration(seconds: 4),
  }) {
    if (_remoteConfigLoaded) return Future<void>.value();
    final inflight = _remoteConfigInFlight;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final cfg = await api.appConfig().timeout(timeout);
        applyRemoteConfig(cfg, flags);
        _remoteConfigLoaded = true;
      } catch (_) {
        // Offline / transient failures leave `_remoteConfigLoaded = false`
        // so the next deep link or room entry retries fetching remote config.
      } finally {
        _remoteConfigInFlight = null;
      }
    }();
    _remoteConfigInFlight = future;
    return future;
  }

  @visibleForTesting
  static void resetRemoteConfigCacheForTest() {
    _remoteConfigLoaded = false;
    _remoteConfigInFlight = null;
    _remoteLiveKitEnabled = false;
    _remoteDecree147Enabled = false;
    _remoteGoogleServerClientId = null;
  }

  /// Applies `features.livekit` from `GET /config`. Safe to call repeatedly.
  static void applyRemoteLiveKitEnabled(Object? raw) {
    if (raw is bool) {
      _remoteLiveKitEnabled = raw;
    }
  }

  static bool _remoteDecree147Enabled = false;

  /// True when `/api/v1/config` reports `features.decree147 == true`.
  static bool get useDecree147 => _remoteDecree147Enabled;

  /// Applies `features.decree147` from `GET /config`. Safe to call repeatedly.
  static void applyRemoteDecree147Enabled(Object? raw) {
    if (raw is bool) {
      _remoteDecree147Enabled = raw;
    }
  }

  /// Shows the dev-login shortcut on the login screen. Only enabled for builds
  /// that explicitly opt in AND whose server has ENABLE_DEV_LOGIN=true.
  static const bool showDevLogin =
      bool.fromEnvironment('SHOW_DEV_LOGIN', defaultValue: false);

  /// Edge backend URL for Cloudflare Realtime SFU, R2 presigned uploads, and AI moderation.
  static const String edgeApiUrl =
      String.fromEnvironment('EDGE_API_URL', defaultValue: 'http://localhost:8787');

  /// QA builds only: forces the Flutter semantics tree on at startup so an
  /// external driver (adb/uiautomator, integration_test) can read widget labels
  /// and tap real controls. Off in production; costs a few KB of RAM when on.
  static const bool qaSemantics =
      bool.fromEnvironment('QA_SEMANTICS', defaultValue: false);

  static const String legalDisclaimerTitle = 'TUYÊN BỐ MIỄN TRỪ TRÁCH NHIỆM CỦA DNK RADIO';

  static const List<String> legalDisclaimerSections = <String>[
    '1. Trách nhiệm Nội dung Người dùng (UGC): DNK Radio là nền tảng công nghệ cung cấp không gian '
        'truyền thanh trực tuyến và giao lưu cộng đồng theo thời gian thực. Mọi phát ngôn, âm thanh, '
        'hình ảnh, bài viết và hành vi tương tác trong phòng Live hoặc trên trang cá nhân đều thuộc '
        'trách nhiệm cá nhân hoàn toàn của người phát sóng (DJ) và người dùng. DNK Radio không đại diện '
        'hay chịu trách nhiệm pháp lý cho các quan điểm cá nhân phát sinh từ người dùng.',
    '2. Quy tắc Cộng đồng & Kiểm duyệt: Nghiêm cấm tuyệt đối việc phát tán nội dung vi phạm pháp luật, '
        'kích động bạo lực, đồi trụy, lừa đảo, xúc phạm danh dự cá nhân/tổ chức hoặc vi phạm bản quyền. '
        'Ban quản trị DNK Radio có toàn quyền giám sát, ngắt sóng trực tiếp ngay lập tức và khóa vĩnh '
        'viễn tài khoản vi phạm mà không cần báo trước.',
    '3. Vật phẩm Ảo, Kim Cương & Tuyên bố Không Cờ Bạc: Kim Cương là vật phẩm ảo phục vụ mục đích '
        'giải trí, đóng góp và gửi tặng ủng hộ giữa người hâm mộ với DJ/Idol trong hệ sinh thái DNK Radio. '
        'Nền tảng TUYỆT ĐỐI không tích hợp bất kỳ tính năng cá cược, đặt kèo, quay hũ hay trò chơi may rủi '
        'đổi thưởng nào nên không phải là hoạt động cờ bạc dưới mọi hình thức. Chính sách nạp/đổi ngược '
        'thu hồi vật phẩm có áp dụng mức chiết khấu vận hành 30% (và phí duy trì nền tảng 10% đối với quà '
        'tặng phòng Live vượt ngưỡng 60 Kim Cương khuyến khích ban đầu) nhằm trang trải chi phí hạ tầng máy '
        'chủ và duy trì hoạt động minh bạch cho đội ngũ DJ.',
    '4. Gián đoạn Kỹ thuật: Chúng tôi luôn nỗ lực duy trì chất lượng truyền dẫn thời gian thực ổn định '
        'nhất, nhưng không chịu trách nhiệm đối với các thiệt hại gián tiếp phát sinh từ sự cố đường '
        'truyền Internet của người dùng, sự cố hạ tầng viễn thông hoặc các trường hợp bất khả kháng.',
  ];

  /// Kept for backwards compatibility — prefer [socketIoOrigin] + [socketPath].
  static String get socketIoUri => socketIoOrigin;
}
