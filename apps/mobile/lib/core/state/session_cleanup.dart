import 'package:flutter/foundation.dart';

/// Zero-dependency teardown registry for post-login singletons (such as
/// `NotificationsState` and `RealtimeNotificationService`) that live in
/// deferred feature pillars on Web.
///
/// Keeping this registry dependency-free lets `AuthState` tear down every
/// lifecycle observer and background listener synchronously on logout,
/// auth-loss, or account switch without pulling deferred chunks into the
/// initial unauthenticated Web bundle.
abstract final class SessionCleanup {
  static final Set<VoidCallback> _hooks = <VoidCallback>{};

  static void register(VoidCallback hook) {
    _hooks.add(hook);
  }

  static void unregister(VoidCallback hook) {
    _hooks.remove(hook);
  }

  /// Runs every registered teardown hook safely (never throws).
  static void runAll() {
    final snapshot = List<VoidCallback>.of(_hooks);
    for (final hook in snapshot) {
      try {
        hook();
      } catch (e) {
        debugPrint('SessionCleanup hook failed: $e');
      }
    }
  }
}
