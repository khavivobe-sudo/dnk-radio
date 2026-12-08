import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'web_platform_bridge.dart';

/// Android deep links into a live room: `dnkradio://live/<roomId>`.
///
/// The manifest already declares the VIEW filter for this scheme, but nothing on
/// the Dart side ever read it — so tapping a shared room link used to open the
/// app on whatever screen it was last on. This bridge closes that gap without a
/// new package: `MainActivity` hands us the raw intent data over [channel], and
/// [MainShell] turns it into a `liveRoom` push.
///
/// Deliberate behaviour:
///  * the initial link survives the splash animation — the native side keeps it
///    and hands it over on `getInitialLink`, so a cold start still lands in the
///    room rather than in the lobby;
///  * a link arriving while the app is running is delivered through [linkStream];
///  * a malformed link is ignored, never thrown.
class AppLinks {
  AppLinks._();

  static final AppLinks instance = AppLinks._();

  static const MethodChannel channel = MethodChannel('app.dnkradio/deep_link');

  /// Room id from the most recent live-room link that has not been consumed yet.
  final ValueNotifier<String?> pendingRoom = ValueNotifier<String?>(null);

  /// DM conversation id from tapping an outside-app DM notification (`dnkradio://dm/<id>`).
  final ValueNotifier<String?> pendingDmConversation = ValueNotifier<String?>(null);

  /// True when the user tapped the Zalo-style quick-bar "Tin nhắn" action (`dnkradio://inbox`).
  final ValueNotifier<bool> pendingOpenInbox = ValueNotifier<bool>(false);

  final StreamController<String> _links = StreamController<String>.broadcast();
  Stream<String> get linkStream => _links.stream;

  final StreamController<String> _dmLinks = StreamController<String>.broadcast();
  Stream<String> get dmLinkStream => _dmLinks.stream;

  final StreamController<void> _inboxLinks = StreamController<void>.broadcast();
  Stream<void> get inboxLinkStream => _inboxLinks.stream;

  bool _started = false;

  static final RegExp _safeRoomIdRe = RegExp(r'^[a-zA-Z0-9_-]{4,64}$');
  static final RegExp _safeNativeIdRe = RegExp(r'^[a-zA-Z0-9_:-]{3,64}$');

  /// Extracts a strictly validated room id from a web URL such as
  /// `https://host/?room=<id>`, `https://host/rooms/<id>`, or `https://host/#/rooms/<id>`.
  @visibleForTesting
  static String? roomIdFromWebUri(Uri uri) {
    final qRoom = (uri.queryParameters['room'] ?? '').trim();
    if (_safeRoomIdRe.hasMatch(qRoom)) return qRoom;

    String? fromSegments(List<String> segments) {
      if (segments.length == 2 && (segments[0] == 'rooms' || segments[0] == 'live')) {
        final candidate = segments[1].trim();
        if (candidate != 'room' && candidate != 'create' && _safeRoomIdRe.hasMatch(candidate)) {
          return candidate;
        }
      }
      return null;
    }

    final fromPath = fromSegments(uri.pathSegments);
    if (fromPath != null) return fromPath;

    final frag = uri.fragment.trim();
    if (frag.isNotEmpty) {
      final fragUri = Uri.tryParse(frag.startsWith('/') ? frag : '/$frag');
      if (fragUri != null) {
        final fq = (fragUri.queryParameters['room'] ?? '').trim();
        if (_safeRoomIdRe.hasMatch(fq)) return fq;
        final fromFragPath = fromSegments(fragUri.pathSegments);
        if (fromFragPath != null) return fromFragPath;
      }
    }
    return null;
  }

  /// Reads the intent the app was launched with and starts listening.
  ///
  /// Safe to call more than once and from any screen: a second call is a no-op.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (kIsWeb) {
      final initialWebRoom =
          WebPlatformBridge.consumeInitialRoomId() ?? roomIdFromWebUri(Uri.base);
      if (initialWebRoom != null && _safeRoomIdRe.hasMatch(initialWebRoom)) {
        pendingRoom.value = initialWebRoom;
        _links.add(initialWebRoom);
      }
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _hook();
    try {
      final initial = await channel.invokeMethod<String>('getInitialLink');
      _absorb(initial);
    } on PlatformException {
      // Host without the bridge (tests, older APK) — nothing to do.
    } on MissingPluginException {
      // Same.
    }
  }

  void _hook() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'link') {
        _absorb(call.arguments is String ? call.arguments as String : null);
      }
    });
  }

  static String? _validatedSingleSegmentId(Uri uri, {bool rejectReservedRoom = false}) {
    final segments = uri.pathSegments;
    // Allow either `/<id>` or `/<id>/` (trailing slash creates a final empty segment),
    // but strictly reject multi-segment paths like `/<id>/extra` or `/<id>/../../admin`.
    final hasTrailingSlash = segments.length == 2 && segments[1].isEmpty;
    if (segments.length != 1 && !hasTrailingSlash) return null;
    final id = segments.first.trim();
    if (!_safeNativeIdRe.hasMatch(id)) return null;
    if (rejectReservedRoom && (id == 'room' || id == 'create')) return null;
    return id;
  }

  /// Accepts `dnkradio://live/<id>` and the `app://live/<id>` form the spec
  /// names, and returns the strictly validated room id. Anything else yields `null`.
  @visibleForTesting
  static String? roomIdOf(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty ||
        value.contains('..') ||
        value.contains('\\') ||
        value.toLowerCase().contains('%2e') ||
        value.toLowerCase().contains('%2f') ||
        value.toLowerCase().contains('%5c')) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (uri.scheme != 'dnkradio' && uri.scheme != 'app') return null;
    if (uri.host != 'live') return null;
    return _validatedSingleSegmentId(uri, rejectReservedRoom: true);
  }

  /// Accepts `dnkradio://dm/<conversationId>` and `app://dm/<conversationId>`.
  @visibleForTesting
  static String? dmConversationIdOf(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty ||
        value.contains('..') ||
        value.contains('\\') ||
        value.toLowerCase().contains('%2e') ||
        value.toLowerCase().contains('%2f') ||
        value.toLowerCase().contains('%5c')) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (uri.scheme != 'dnkradio' && uri.scheme != 'app') return null;
    if (uri.host != 'dm') return null;
    return _validatedSingleSegmentId(uri);
  }

  /// True when [raw] targets the inbox (`dnkradio://inbox` or `app://inbox`).
  @visibleForTesting
  static bool isInboxLink(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return false;
    final uri = Uri.tryParse(value);
    if (uri == null) return false;
    return (uri.scheme == 'dnkradio' || uri.scheme == 'app') && uri.host == 'inbox';
  }

  void _absorb(String? raw) {
    final roomId = roomIdOf(raw);
    if (roomId != null) {
      pendingRoom.value = roomId;
      _links.add(roomId);
      return;
    }
    final dmId = dmConversationIdOf(raw);
    if (dmId != null) {
      pendingDmConversation.value = dmId;
      _dmLinks.add(dmId);
      return;
    }
    if (isInboxLink(raw)) {
      pendingOpenInbox.value = true;
      _inboxLinks.add(null);
    }
  }

  /// Marks the pending link as handled so a rebuild does not re-open the room.
  void consume() => pendingRoom.value = null;

  void consumeDm() => pendingDmConversation.value = null;

  void consumeInbox() => pendingOpenInbox.value = false;
}
