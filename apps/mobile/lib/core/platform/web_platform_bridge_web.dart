import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('window.__dnkWebBridge')
external _DnkJsBridge? get _jsBridge;

@JS('window.addEventListener')
external void _windowAddEventListener(String type, JSFunction listener);

@JS('window.location.reload')
external void _windowLocationReload();

extension type _DnkJsBridge(JSObject _) implements JSObject {
  external void setDocumentMeta(String title, String themeColorHex);
  external void setMediaSession(
    String title,
    String artist,
    String album,
    String artworkUrl,
    bool isPlaying,
  );
  external void clearMediaSession();
  external bool canInstallPwa();
  external JSPromise<JSString> promptInstallPwa();
  external bool isFullscreen();
  external bool toggleFullscreen();
  external bool copyText(String text);
  external String consumeInitialRoomId();
  external bool openTrustedExternal(String url);
  external String getOrigin();
  external bool isStandalone();
  external JSPromise<JSBoolean> recoverFromStaleBundle(bool force);
  external JSPromise<JSBoolean> unlockLiveKitAudio();
  external bool setLiveKitAudioOutput(String cid, double volume, bool muted);
  external JSPromise<JSAny?> pickImageBytes(
    String accept,
    int maxDimension,
    double quality,
  );
  external JSPromise<JSAny?> pickMultiImageBytes(
    String accept,
    int maxDimension,
    double quality,
    int maxCount,
  );
  external JSPromise<JSAny?> normalizeImageBytes(
    JSUint8Array bytes,
    String mimeType,
    int maxDimension,
    double quality,
    bool forceJpeg,
  );
}

extension type _PickedImageResult(JSObject _) implements JSObject {
  external JSUint8Array? get bytes;
  external JSString? get mimeType;
  external JSString? get name;
}

extension type _PickedMultiImageResult(JSObject _) implements JSObject {
  external JSArray<JSAny?>? get items;
}

extension type _NormalizedImageResult(JSObject _) implements JSObject {
  external JSUint8Array? get bytes;
  external JSString? get mimeType;
}

extension type _CustomEventLike(JSObject _) implements JSObject {
  external _EventDetailLike? get detail;
}

extension type _EventDetailLike(JSObject _) implements JSObject {
  external JSString? get action;
  external JSBoolean? get available;
  external JSBoolean? get fullscreen;
}

const Set<String> _allowedMediaActions = {'play', 'pause', 'stop'};
final RegExp _safeRoomIdRe = RegExp(r'^[a-zA-Z0-9_-]{4,64}$');

final StreamController<String> _mediaCtrl = StreamController<String>.broadcast();
final StreamController<bool> _pwaCtrl = StreamController<bool>.broadcast();
final StreamController<bool> _fullscreenCtrl = StreamController<bool>.broadcast();
bool _listenersWired = false;

void _ensureListeners() {
  if (_listenersWired) return;
  _listenersWired = true;
  try {
    _windowAddEventListener(
      'dnk:media-action',
      ((JSAny? ev) {
        try {
          if (ev == null) return;
          final custom = ev as _CustomEventLike;
          final action = custom.detail?.action?.toDart ?? '';
          if (_allowedMediaActions.contains(action)) _mediaCtrl.add(action);
        } catch (_) {}
      }).toJS,
    );
    _windowAddEventListener(
      'dnk:pwa-ready',
      ((JSAny? ev) {
        try {
          if (ev == null) return;
          final custom = ev as _CustomEventLike;
          final avail = custom.detail?.available?.toDart ?? false;
          _pwaCtrl.add(avail);
        } catch (_) {}
      }).toJS,
    );
    _windowAddEventListener(
      'dnk:fullscreen-change',
      ((JSAny? ev) {
        try {
          if (ev == null) return;
          final custom = ev as _CustomEventLike;
          final active = custom.detail?.fullscreen?.toDart ?? false;
          _fullscreenCtrl.add(active);
        } catch (_) {}
      }).toJS,
    );
  } catch (_) {}
}

Stream<String> get mediaActions {
  _ensureListeners();
  return _mediaCtrl.stream;
}

Stream<bool> get pwaAvailableStream {
  _ensureListeners();
  return _pwaCtrl.stream;
}

Stream<bool> get fullscreenStream {
  _ensureListeners();
  return _fullscreenCtrl.stream;
}

bool get canInstallPwa {
  try {
    return _jsBridge?.canInstallPwa() ?? false;
  } catch (_) {
    return false;
  }
}

bool get isFullscreen {
  try {
    return _jsBridge?.isFullscreen() ?? false;
  } catch (_) {
    return false;
  }
}

bool get isStandalone {
  try {
    return _jsBridge?.isStandalone() ?? false;
  } catch (_) {
    return false;
  }
}

String get pageOrigin {
  try {
    return _jsBridge?.getOrigin() ?? '';
  } catch (_) {
    return '';
  }
}

void setDocumentMeta({required String title, String? themeColorHex}) {
  try {
    _jsBridge?.setDocumentMeta(title, themeColorHex ?? '');
  } catch (_) {}
}

void setMediaSession({
  required String title,
  required String artist,
  required String album,
  String? artworkUrl,
  required bool isPlaying,
}) {
  _ensureListeners();
  try {
    _jsBridge?.setMediaSession(
      title,
      artist,
      album,
      artworkUrl ?? '',
      isPlaying,
    );
  } catch (_) {}
}

void clearMediaSession() {
  try {
    _jsBridge?.clearMediaSession();
  } catch (_) {}
}

Future<String> promptInstallPwa() async {
  try {
    final b = _jsBridge;
    if (b == null) return 'unavailable';
    final res = await b.promptInstallPwa().toDart;
    return res.toDart;
  } catch (_) {
    return 'unavailable';
  }
}

bool toggleFullscreen() {
  try {
    return _jsBridge?.toggleFullscreen() ?? false;
  } catch (_) {
    return false;
  }
}

bool copyText(String text) {
  try {
    return _jsBridge?.copyText(text) ?? false;
  } catch (_) {
    return false;
  }
}

String? consumeInitialRoomId() {
  try {
    final raw = (_jsBridge?.consumeInitialRoomId() ?? '').trim();
    if (raw.isEmpty || !_safeRoomIdRe.hasMatch(raw)) return null;
    return raw;
  } catch (_) {
    return null;
  }
}

bool openTrustedExternal(String url) {
  try {
    return _jsBridge?.openTrustedExternal(url) ?? false;
  } catch (_) {
    return false;
  }
}

void reloadPage() {
  try {
    final b = _jsBridge;
    if (b != null) {
      unawaited(b.recoverFromStaleBundle(true).toDart);
      return;
    }
    _windowLocationReload();
  } catch (_) {}
}

Future<bool> recoverFromStaleBundle({bool force = false}) async {
  try {
    final b = _jsBridge;
    if (b == null) {
      if (force) _windowLocationReload();
      return force;
    }
    final ok = await b.recoverFromStaleBundle(force).toDart;
    return ok.toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> unlockLiveKitAudio() async {
  try {
    final b = _jsBridge;
    if (b == null) return true;
    final ok = await b.unlockLiveKitAudio().toDart;
    return ok.toDart;
  } catch (_) {
    return false;
  }
}

bool setLiveKitAudioOutput(
  String cid, {
  required double volume,
  required bool muted,
}) {
  try {
    return _jsBridge?.setLiveKitAudioOutput(cid, volume, muted) ?? false;
  } catch (_) {
    return false;
  }
}

Future<({Uint8List bytes, String mimeType, String name})?> pickImageBytes({
  String accept = 'image/*',
  int maxDimension = 1600,
  double quality = 0.88,
}) async {
  try {
    final b = _jsBridge;
    if (b == null) return null;
    final raw = await b.pickImageBytes(accept, maxDimension, quality).toDart;
    if (raw == null || raw.isUndefinedOrNull) return null;
    final res = raw as _PickedImageResult;
    final bytes = res.bytes?.toDart;
    if (bytes == null || bytes.isEmpty) return null;
    final mime = res.mimeType?.toDart ?? 'image/jpeg';
    final name = res.name?.toDart ?? 'image.jpg';
    return (bytes: bytes, mimeType: mime, name: name);
  } catch (_) {
    return null;
  }
}

Future<List<({Uint8List bytes, String mimeType, String name})>> pickMultiImageBytes({
  String accept = 'image/*',
  int maxDimension = 1600,
  double quality = 0.88,
  int maxCount = 9,
}) async {
  try {
    final b = _jsBridge;
    if (b == null) return const [];
    final raw = await b.pickMultiImageBytes(accept, maxDimension, quality, maxCount).toDart;
    if (raw == null || raw.isUndefinedOrNull) return const [];
    final res = raw as _PickedMultiImageResult;
    final items = res.items?.toDart;
    if (items == null || items.isEmpty) return const [];
    final out = <({Uint8List bytes, String mimeType, String name})>[];
    for (final entry in items) {
      if (entry == null || entry.isUndefinedOrNull) continue;
      final item = entry as _PickedImageResult;
      final bytes = item.bytes?.toDart;
      if (bytes == null || bytes.isEmpty) continue;
      out.add((
        bytes: bytes,
        mimeType: item.mimeType?.toDart ?? 'image/jpeg',
        name: item.name?.toDart ?? 'image.jpg',
      ));
    }
    return out;
  } catch (_) {
    return const [];
  }
}

Future<({Uint8List bytes, String mimeType})?> normalizeImageForUpload(
  Uint8List bytes, {
  String mimeType = 'image/jpeg',
  int maxDimension = 1600,
  double quality = 0.86,
  bool forceJpeg = false,
}) async {
  try {
    final b = _jsBridge;
    if (b == null || bytes.isEmpty) return null;
    final raw = await b
        .normalizeImageBytes(bytes.toJS, mimeType, maxDimension, quality, forceJpeg)
        .toDart;
    if (raw == null || raw.isUndefinedOrNull) return null;
    final result = raw as _NormalizedImageResult;
    final outBytes = result.bytes?.toDart;
    final outMime = result.mimeType?.toDart ?? 'image/jpeg';
    if (outBytes == null || outBytes.isEmpty) return null;
    return (bytes: outBytes, mimeType: outMime);
  } catch (_) {
    return null;
  }
}
