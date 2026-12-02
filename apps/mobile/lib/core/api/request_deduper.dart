import 'dart:async';

/// Collapses concurrent identical requests into a single in-flight call.
///
/// The failure this prevents is concrete and common in this app: a user
/// double-taps "Tặng quà" or a page fires two `FutureBuilder`s against the same
/// endpoint during a rebuild, and the server receives two identical GETs. With
/// a slow link both are in flight for a second, the UI flickers twice, and any
/// server-side rate limiter sees double traffic.
///
/// **It is deliberately not a cache.** The entry is removed the moment the
/// future settles, so the next caller always gets a live request. Caching a
/// result here would silently serve stale rooms, wallets and message lists —
/// a far worse bug than a duplicate request.
class RequestDeduper {
  RequestDeduper();

  /// In-flight futures keyed by request identity.
  ///
  /// The value is a `Future<Object?>` because Dart is not generic over map
  /// entries: callers that ask for `T` cast back through the typed wrapper
  /// [run], which is where the type contract actually lives.
  final Map<String, Future<Object?>> _inFlight = <String, Future<Object?>>{};

  /// Number of requests currently in flight (diagnostics/tests).
  int get inFlightCount => _inFlight.length;

  /// True when [key] already has a request running.
  bool isInFlight(String key) => _inFlight.containsKey(key);

  /// Runs [fn] unless an identical request is already running, in which case the
  /// caller receives that same future.
  ///
  /// The map entry is removed in a `whenComplete`, which runs on success **and**
  /// on failure — the important half. If a failed request were left in the map,
  /// every later caller would receive the same already-rejected future and the
  /// feature would be permanently broken until the app restarted.
  Future<T> run<T>(String key, Future<T> Function() fn) {
    final existing = _inFlight[key];
    if (existing != null) {
      // Same request already running: share it, do not start a second one.
      return existing.then((value) => value as T);
    }

    final future = fn();
    // Store the untyped future so any caller of the same key can share it even
    // if it narrows the result differently; the cast happens per call site.
    _inFlight[key] = future;

    return future.whenComplete(() {
      _inFlight.remove(key);
    });
  }

  /// Builds a stable dedupe key from the request identity.
  ///
  /// Query parameters are sorted so `?a=1&b=2` and `?b=2&a=1` are recognised as
  /// the same request; without that, a map rebuilt in a different insertion
  /// order would defeat the deduper for exactly the cases it exists for.
  static String keyFor(
    String method,
    String path, [
    Map<String, dynamic>? query,
  ]) {
    final buffer = StringBuffer(method.toUpperCase())..write(' ')..write(path);
    if (query != null && query.isNotEmpty) {
      final keys = query.keys.where((k) => query[k] != null).toList()..sort();
      for (final key in keys) {
        buffer
          ..write('&')
          ..write(key)
          ..write('=')
          ..write(query[key]);
      }
    }
    return buffer.toString();
  }

  /// Drops every in-flight entry without cancelling the requests themselves.
  ///
  /// Used by tests and on hard session resets; the underlying HTTP calls keep
  /// running, they are simply no longer shared.
  void clear() => _inFlight.clear();
}
