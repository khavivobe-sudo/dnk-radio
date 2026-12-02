import 'dart:async';
import 'dart:io'
    show Directory, File, FileSystemException, HttpException, Platform;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/config/app_config.dart';
import 'gift_models.dart';

/// Gói B / LUỒNG 3 — gift video/audio download + disk cache (§3.5 rules 1–2).
///
/// Responsibilities:
///  * download a tier's `videoUrl` / `audioUrl` into `<temp>/dnk_gift_assets/`
///    exactly once;
///  * validate the cached file against the catalog's `bytes` (integrity), so a
///    truncated download is never played;
///  * evict least-recently-used files once the directory exceeds
///    [kGiftCacheMaxBytes] (200 MB);
///  * **preload only after 5 s in the room** — never on the gift tap, which is
///    what caused the old 1–2 s white flash (§3.5 rule 1);
///  * fail soft: every failure returns `null` so the caller falls back to the
///    painted puppet. A missing CDN must never break the live room.
///
/// **Web:** there is no writable temp directory, so [isSupported] is false and
/// callers stream the URL directly through `VideoPlayerController.networkUrl`
/// (the HTML5 `<video>` element buffers on its own). Every file method here then
/// degrades to a safe `null`.
///
/// The `dart:io` import is compile-safe on web in this SDK (the library exists
/// as a runtime-throwing stub); every entry point is additionally gated behind
/// [isSupported], so no file API is ever touched in a browser.
///
/// **Network type:** `connectivity_plus` is not a dependency, so Wi-Fi cannot be
/// detected. The contract's "Wi-Fi only" preference is approximated by the
/// mandatory 5 s wait before any preload (see [kGiftPreloadDelay]).
/// TODO(gift-ui): gate preload on Wi-Fi once `connectivity_plus` is approved.
class GiftAssetCache {
  GiftAssetCache({
    http.Client? client,
    this.downloadTimeout = const Duration(seconds: 25),
    this.maxBytes = kGiftCacheMaxBytes,
    // `_client` cannot be an initializing formal: Dart forbids named parameters
    // starting with an underscore, and `client:` reads better at call sites.
    // ignore: prefer_initializing_formals
  }) : _client = client;

  /// Directory name inside the platform temp dir.
  static const String folderName = 'dnk_gift_assets';

  final http.Client? _client;
  final Duration downloadTimeout;

  /// Total size allowed in the cache directory before eviction.
  final int maxBytes;

  /// In-flight downloads keyed by destination path, so two callers asking for
  /// the same tier share a single HTTP request.
  final Map<String, Future<File?>> _inflight = <String, Future<File?>>{};

  Directory? _dir;
  http.Client? _ownedClient;
  bool _disposed = false;

  /// False on web where file caching is pointless.
  static bool get isSupported => !kIsWeb;

  http.Client get _http => _client ?? (_ownedClient ??= http.Client());

  /// `<temp>/dnk_gift_assets`, created on demand. `null` when unsupported.
  Future<Directory?> _ensureDir() async {
    if (!isSupported || _disposed) return null;
    final cached = _dir;
    if (cached != null) return cached;
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}${Platform.pathSeparator}$folderName');
      if (!await dir.exists()) await dir.create(recursive: true);
      return _dir = dir;
    } catch (error) {
      debugPrint('GiftAssetCache: temp dir unavailable ($error)');
      return null;
    }
  }

  /// Stable on-disk name for a remote URL, keeping the extension so platform
  /// decoders can sniff the container (`.mp4`, `.m4a`, …).
  ///
  /// The extension is stripped from the stem first and only re-appended when it
  /// is on the media allowlist, so a hostile `…/x.exe` URL cannot smuggle an
  /// executable-looking suffix into the cache directory.
  static String fileNameFor(String url) {
    final uri = Uri.tryParse(url);
    final lastSegment = uri == null
        ? url
        : (uri.pathSegments.isEmpty ? '' : uri.pathSegments.last);
    final clean = lastSegment.split('?').first;
    final ext = _extensionOf(clean);
    final stemSource = _stripExtension(clean);
    // FNV-1a over the whole URL: stable across runs, safe as a file name.
    var hash = 0x811c9dc5;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    final stem = stemSource.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final trimmed = stem.length > 48 ? stem.substring(stem.length - 48) : stem;
    return '${hash.toRadixString(16).padLeft(8, '0')}_$trimmed$ext';
  }

  /// Drops a trailing `.ext` (1–8 word chars) from a file name.
  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return name;
    final suffix = name.substring(dot + 1);
    if (suffix.length > 8) return name;
    for (final unit in suffix.codeUnits) {
      final isAlnum =
          (unit >= 0x30 && unit <= 0x39) || // 0-9
          (unit >= 0x41 && unit <= 0x5a) || // A-Z
          (unit >= 0x61 && unit <= 0x7a); // a-z
      if (!isAlnum) return name;
    }
    return name.substring(0, dot);
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    final ext = name.substring(dot).toLowerCase();
    const allowed = <String>{
      '.mp4',
      '.m4v',
      '.mov',
      '.webm',
      '.mkv',
      '.m4a',
      '.aac',
      '.mp3',
      '.ogg',
      '.opus',
      '.wav',
    };
    return allowed.contains(ext) ? ext : '';
  }

  /// Returns the cached file for [url], downloading it when missing.
  ///
  /// [expectedBytes] comes from the catalog `bytes` field; a mismatch means the
  /// file is stale or truncated and is downloaded again. Any failure ⇒ `null`.
  /// Gift tier rows were seeded with an absolute URL built from the server's
  /// `PUBLIC_BASE_URL`. If that was a dev machine, the row keeps
  /// `http://localhost:8080/...` forever and the phone resolves *itself* →
  /// `SocketException: Connection refused`. Relative paths and loopback origins
  /// are therefore resolved against the API origin this build talks to, while
  /// real CDN hosts are left untouched.
  static String resolveRemote(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return raw;
    var base = AppConfig.baseApiUrl;
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    if (raw.startsWith('/')) return '$base$raw';
    final uri = Uri.tryParse(raw);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return raw;
    }
    final host = uri.host.toLowerCase();
    const loopback = <String>{
      'localhost',
      '127.0.0.1',
      '0.0.0.0',
      '10.0.2.2',
      '::1',
    };
    if (!loopback.contains(host)) return raw;
    final rest = raw.substring(uri.origin.length);
    return rest.isEmpty ? base : '$base$rest';
  }

  Future<File?> ensureCached(String? url, {int? expectedBytes}) async {
    if (!isSupported || _disposed) return null;
    final remote = resolveRemote((url ?? '').trim());
    if (remote.isEmpty) return null;
    final uri = Uri.tryParse(remote);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }

    final dir = await _ensureDir();
    if (dir == null) return null;
    final target = File(
      '${dir.path}${Platform.pathSeparator}${fileNameFor(remote)}',
    );

    final pending = _inflight[target.path];
    if (pending != null) return pending;

    final future = _ensureCachedInner(target, remote, expectedBytes);
    _inflight[target.path] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(target.path);
    }
  }

  Future<File?> _ensureCachedInner(
    File target,
    String url,
    int? expectedBytes,
  ) async {
    try {
      if (await target.exists()) {
        final length = await target.length();
        final valid =
            expectedBytes == null || expectedBytes <= 0
            ? length > 0
            : length == expectedBytes;
        if (valid) {
          // Touch for LRU ordering.
          await target.setLastModified(DateTime.now());
          return target;
        }
        await target.delete();
      }
      await _download(url, target);
      return target;
    } catch (error) {
      debugPrint('GiftAssetCache: "${_short(url)}" failed ($error)');
      try {
        if (await target.exists()) await target.delete();
      } catch (_) {
        // Best-effort cleanup only.
      }
      return null;
    }
  }

  /// Streams [url] into [target] through a `.part` file, then renames.
  ///
  /// The rename makes a half-written file unreachable, so a crash mid-download
  /// can never leave a corrupt `*.mp4` that a decoder would later reject.
  Future<void> _download(String url, File target) async {
    final part = File('${target.path}.part');
    if (await part.exists()) await part.delete();

    final response = await _http
        .send(http.Request('GET', Uri.parse(url)))
        .timeout(
          downloadTimeout,
          onTimeout: () => throw TimeoutException(
            'gift asset download timed out',
            downloadTimeout,
          ),
        );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    }

    final sink = part.openWrite();
    try {
      await response.stream.pipe(sink);
    } finally {
      try {
        await sink.flush();
      } catch (_) {}
      try {
        await sink.close();
      } catch (_) {}
    }
    if (!await part.exists() || await part.length() <= 0) {
      throw const FileSystemException('empty gift asset download');
    }
    await part.rename(target.path);
    await enforceBudget();
  }

  /// Prepares both the video and its detached audio track for [tier].
  ///
  /// Returns `null` when no video could be cached — the signal for the host to
  /// keep rendering the painted puppet.
  Future<GiftCachedAssets?> prepareTier(GiftAssetTier tier) async {
    if (!isSupported || _disposed || !tier.isVideo) return null;
    final video = await ensureCached(tier.videoUrl, expectedBytes: tier.bytes);
    if (video == null) return null;
    // Audio is optional: the visual is the gift, the track is the garnish.
    final audio = await ensureCached(tier.audioUrl);
    return GiftCachedAssets(video: video, audio: audio);
  }

  /// Evicts least-recently-used files until the directory fits [maxBytes].
  Future<void> enforceBudget() async {
    if (!isSupported || _disposed) return;
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      final entries = <({File file, int size, DateTime touched})>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          entries.add((file: entity, size: stat.size, touched: stat.modified));
        } catch (_) {
          // A file that vanished mid-scan is fine to skip.
        }
      }
      var total = 0;
      for (final entry in entries) {
        total += entry.size;
      }
      if (total <= maxBytes) return;
      // Oldest first so freshly downloaded assets win.
      entries.sort((a, b) => a.touched.compareTo(b.touched));
      for (final entry in entries) {
        if (total <= maxBytes) break;
        try {
          await entry.file.delete();
          total -= entry.size;
        } catch (_) {
          // Locked file: skip and try the next one.
        }
      }
    } catch (error) {
      debugPrint('GiftAssetCache: budget sweep failed ($error)');
    }
  }

  /// Total bytes currently held by the cache (0 when unsupported).
  Future<int> currentSizeBytes() async {
    if (!isSupported || _disposed) return 0;
    final dir = await _ensureDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  /// Deletes every cached asset (called when the room tears down).
  Future<void> clear() async {
    if (!isSupported || _disposed) return;
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _inflight.clear();
    _ownedClient?.close();
    _ownedClient = null;
  }
}

/// A tier that is ready to play from disk.
class GiftCachedAssets {
  const GiftCachedAssets({required this.video, this.audio});

  final File video;

  /// Detached audio track (§3.5 rule 4) — played by its own player, never mixed
  /// into the room's microphone/WebRTC track.
  final File? audio;

  bool get hasAudio => audio != null;
}

/// Owns the shared [GiftAssetCache] and the 5-second preload gate.
///
/// The live room calls [enterRoom] once when it opens and [leaveRoom] when it
/// closes. Preloading begins only after [kGiftPreloadDelay], exactly as the
/// contract requires, and only for gifts the catalog marked `renderer: video`.
class GiftAssetPreloader {
  GiftAssetPreloader({GiftAssetCache? cache})
    : cache = cache ?? GiftAssetCache();

  final GiftAssetCache cache;

  Timer? _timer;
  bool _entered = false;
  bool _disposed = false;
  int _generation = 0;

  /// Gift codes warmed for the current tier, so re-entry does not re-download.
  final Set<String> _warmed = <String>{};

  bool get isArmed => _entered && _timer != null;
  bool get hasStarted => _warmed.isNotEmpty;

  /// Schedules a background warm-up [kGiftPreloadDelay] after entering the room.
  ///
  /// [codes] is the catalog list; only codes whose assets can render video are
  /// fetched. Nothing is downloaded inside this call.
  void enterRoom(
    Iterable<String> codes, {
    String? tier,
    Duration delay = kGiftPreloadDelay,
  }) {
    if (_disposed) return;
    _entered = true;
    final activeTier = tier ?? pickGiftTier();
    final generation = ++_generation;
    final snapshot = List<String>.of(codes);
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_warm(snapshot, activeTier, generation));
    });
  }

  /// Cancels the pending warm-up and forgets the room (leaving the room).
  void leaveRoom() {
    _entered = false;
    _timer?.cancel();
    _timer = null;
    _generation++;
  }

  Future<void> _warm(
    List<String> codes,
    String tier,
    int generation,
  ) async {
    if (_disposed || generation != _generation) return;
    for (final code in codes) {
      if (_disposed || generation != _generation) return;
      if (_warmed.contains(code)) continue;
      final assets = GiftRenderAssetsRegistry.of(code);
      if (!assets.canRenderVideo(tier)) continue;
      final cached = await cache.prepareTier(assets.tierFor(tier));
      if (_disposed || generation != _generation) return;
      if (cached != null) _warmed.add(code);
    }
  }

  /// Synchronously reports a previously warmed code (skip a re-download).
  bool isWarm(String code) => _warmed.contains(code);

  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    _timer = null;
    _warmed.clear();
    cache.dispose();
  }
}

String _short(String value, [int max = 64]) =>
    value.length <= max ? value : '${value.substring(0, max)}…';
