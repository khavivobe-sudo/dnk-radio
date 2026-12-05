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
  static const String version = '7.7.0';
  static const String buildNumber = '80';

  /// True when `--dart-define=BASE_API_URL=...` was explicitly supplied at build time.
  static const bool hasExplicitBaseApiUrl = bool.hasEnvironment('BASE_API_URL');

  /// REST base URL, e.g. `http://localhost:8080`.
  static const String baseApiUrl =
      String.fromEnvironment('BASE_API_URL', defaultValue: 'http://localhost:8080');

  /// WebSocket endpoint. `WS_URL` is the full Socket.IO URL, e.g.
  /// `ws://localhost:8080/rt` â€” the trailing path (`/rt`) is the *Socket.IO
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

  /// Google OAuth *server* (web) client id â€” required on Android for idToken.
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
  /// default â€” a missing field on an older backend must not switch Google off.
  static void applyRemoteGoogleClientId(Object? raw) {
    if (raw is! String) return;
    final value = raw.trim();
    if (value.isEmpty || value == _remoteGoogleServerClientId) return;
    _remoteGoogleServerClientId = value;
  }

  /// True when some Google config is present (compile-time or remote).
  static bool get hasGoogleClientId =>
      effectiveGoogleServerClientId.isNotEmpty || googleIosClientId.isNotEmpty;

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

  static const String legalDisclaimerTitle = 'TUYÃŠN Bá» MIá»„N TRá»ª TRÃCH NHIá»†M Cá»¦A DNK RADIO';

  static const List<String> legalDisclaimerSections = <String>[
    '1. TrÃ¡ch nhiá»‡m Ná»™i dung NgÆ°á»i dÃ¹ng (UGC): DNK Radio lÃ  ná»n táº£ng cÃ´ng nghá»‡ cung cáº¥p khÃ´ng gian '
        'truyá»n thanh trá»±c tuyáº¿n vÃ  giao lÆ°u cá»™ng Ä‘á»“ng theo thá»i gian thá»±c. Má»i phÃ¡t ngÃ´n, Ã¢m thanh, '
        'hÃ¬nh áº£nh, bÃ i viáº¿t vÃ  hÃ nh vi tÆ°Æ¡ng tÃ¡c trong phÃ²ng Live hoáº·c trÃªn trang cÃ¡ nhÃ¢n Ä‘á»u thuá»™c '
        'trÃ¡ch nhiá»‡m cÃ¡ nhÃ¢n hoÃ n toÃ n cá»§a ngÆ°á»i phÃ¡t sÃ³ng (DJ) vÃ  ngÆ°á»i dÃ¹ng. DNK Radio khÃ´ng Ä‘áº¡i diá»‡n '
        'hay chá»‹u trÃ¡ch nhiá»‡m phÃ¡p lÃ½ cho cÃ¡c quan Ä‘iá»ƒm cÃ¡ nhÃ¢n phÃ¡t sinh tá»« ngÆ°á»i dÃ¹ng.',
    '2. Quy táº¯c Cá»™ng Ä‘á»“ng & Kiá»ƒm duyá»‡t: NghiÃªm cáº¥m tuyá»‡t Ä‘á»‘i viá»‡c phÃ¡t tÃ¡n ná»™i dung vi pháº¡m phÃ¡p luáº­t, '
        'kÃ­ch Ä‘á»™ng báº¡o lá»±c, Ä‘á»“i trá»¥y, lá»«a Ä‘áº£o, xÃºc pháº¡m danh dá»± cÃ¡ nhÃ¢n/tá»• chá»©c hoáº·c vi pháº¡m báº£n quyá»n. '
        'Ban quáº£n trá»‹ DNK Radio cÃ³ toÃ n quyá»n giÃ¡m sÃ¡t, ngáº¯t sÃ³ng trá»±c tiáº¿p ngay láº­p tá»©c vÃ  khÃ³a vÄ©nh '
        'viá»…n tÃ i khoáº£n vi pháº¡m mÃ  khÃ´ng cáº§n bÃ¡o trÆ°á»›c.',
    '3. Váº­t pháº©m áº¢o & Kim CÆ°Æ¡ng: Äiá»ƒm thÆ°á»Ÿng vÃ  Kim CÆ°Æ¡ng trong á»©ng dá»¥ng lÃ  Ä‘Æ¡n vá»‹ váº­t pháº©m áº£o phá»¥c vá»¥ '
        'má»¥c Ä‘Ã­ch giáº£i trÃ­ vÃ  táº·ng quÃ  tÆ°Æ¡ng tÃ¡c trong há»‡ sinh thÃ¡i DNK Radio, khÃ´ng cÃ³ giÃ¡ trá»‹ quy Ä‘á»•i '
        'ngÆ°á»£c thÃ nh tiá»n máº·t hay tÃ i sáº£n ngoÃ i Ä‘á»i thá»±c dÆ°á»›i báº¥t ká»³ hÃ¬nh thá»©c nÃ o.',
    '4. GiÃ¡n Ä‘oáº¡n Ká»¹ thuáº­t: ChÃºng tÃ´i luÃ´n ná»— lá»±c duy trÃ¬ cháº¥t lÆ°á»£ng truyá»n dáº«n thá»i gian thá»±c á»•n Ä‘á»‹nh '
        'nháº¥t, nhÆ°ng khÃ´ng chá»‹u trÃ¡ch nhiá»‡m Ä‘á»‘i vá»›i cÃ¡c thiá»‡t háº¡i giÃ¡n tiáº¿p phÃ¡t sinh tá»« sá»± cá»‘ Ä‘Æ°á»ng '
        'truyá»n Internet cá»§a ngÆ°á»i dÃ¹ng, sá»± cá»‘ háº¡ táº§ng viá»…n thÃ´ng hoáº·c cÃ¡c trÆ°á»ng há»£p báº¥t kháº£ khÃ¡ng.',
  ];

  /// Kept for backwards compatibility â€” prefer [socketIoOrigin] + [socketPath].
  static String get socketIoUri => socketIoOrigin;
}
