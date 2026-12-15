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
  external JSPromise<JSAny?> normalizeImageBytes(
    JSUint8Array bytes,
    String mimeType,
    int maxDimension,
    double quality,
    bool forceJpeg,
  );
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
    _windowLocationReload();
  } catch (_) {}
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
