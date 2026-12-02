"""Wire the new infrastructure into `main.dart` and `AppServices`.

## Why this is required

Three subsystems were built but never connected:

  * `ErrorReporter` — installed handlers that nothing installs.
  * `FeatureFlags` — resolved values that nothing loads, so no flag can be read.
  * `ConnectivityState` — a probe that nothing calls, so offline detection never runs.

A subsystem that is not wired is worse than one that does not exist: it passes its
unit tests, appears in the architecture doc, and does nothing in production.

## What changes

  1. `main.dart` installs the reporter **first**, before any other initialisation, so
     a failure during bootstrap is also captured.
  2. Feature flags are loaded from `LocalStore` at boot, and remote values are applied
     when the API config arrives.
  3. `ConnectivityState` is constructed, its probe pointed at the real health
     endpoint, and handed to `ApiClient` so requests can fail fast when offline.
  4. `AppServices` carries all three, so any widget can read them through `context`.

Run: python tools/wire_infrastructure.py
"""
from __future__ import annotations

import io
import sys

APP = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\app.dart"
MAIN = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\main.dart"
SERVICES = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\core\app_services.dart"


def patch_main() -> None:
    s = io.open(MAIN, encoding="utf-8").read()

    # ---- imports -------------------------------------------------------
    if "core/diagnostics/error_reporter.dart" not in s:
        s = s.replace(
            "import 'core/api/api_client.dart';",
            "import 'core/api/api_client.dart';\n"
            "import 'core/config/feature_flags.dart';\n"
            "import 'core/diagnostics/error_reporter.dart';\n"
            "import 'core/state/connectivity_state.dart';",
            1,
        )

    # ---- install the reporter before anything else ---------------------
    old_handlers = """  // Never let an unhandled UI/async fault take the whole process down. On
  // Android a render or plugin exception used to surface as "app tự văng"; from
  // now on the frame that failed is replaced by a branded fallback and the rest
  // of the app (audio session included) keeps running.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('DNK/SOFT-ERROR ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('DNK/UNCAUGHT $error');
    return true;
  };"""

    new_handlers = """  // Error reporting is installed FIRST: a failure during bootstrap is exactly the
  // kind of bug that otherwise leaves no trace.
  //
  // The reporter keeps a bounded breadcrumb trail and groups repeats, so 500 copies
  // of one crash are one issue with a count. It never uploads by itself — `flush()`
  // is called by the app when connectivity allows.
  ErrorReporter.instance.install();

  // Never let an unhandled UI/async fault take the whole process down. On
  // Android a render or plugin exception used to surface as "app tự văng"; from
  // now on the frame that failed is replaced by a branded fallback and the rest
  // of the app (audio session included) keeps running.
  //
  // The reporter's own handlers run inside `install()` above; these stay because
  // they also drive the on-screen fallback and the QA console line.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('DNK/SOFT-ERROR ${details.exceptionAsString()}');
    ErrorReporter.instance.record(
      details.exception,
      stack: details.stack?.toString(),
      context: <String, Object?>{'library': details.library},
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('DNK/UNCAUGHT $error');
    ErrorReporter.instance.record(error, stack: stack.toString(), fatal: true);
    return true;
  };"""

    assert s.count(old_handlers) == 1, "error handlers block not found"
    s = s.replace(old_handlers, new_handlers, 1)

    # ---- construct flags + connectivity after the store exists --------
    old_boot = """  final clock = ClockSync();
  final api = ApiClient(store: store, clock: clock);"""
    new_boot = """  // Feature flags: local overrides from disk now, remote values once /config lands.
  final flags = FeatureFlags(store: store);
  await flags.load();
  ErrorReporter.instance.breadcrumb(
    'boot: flags loaded',
    category: 'boot',
    data: <String, Object?>{'count': FeatureFlag.values.length},
  );

  final clock = ClockSync();
  final api = ApiClient(store: store, clock: clock);

  // Offline detection. The probe uses the real health endpoint, so "online" means
  // "the backend answered", not "the radio is on".
  final connectivity = ConnectivityState(
    probe: () async {
      try {
        await api.health();
        return true;
      } catch (_) {
        return false;
      }
    },
  );
  api.connectivity = connectivity;"""

    assert s.count(old_boot) == 1, "boot block not found"
    s = s.replace(old_boot, new_boot, 1)

    # ---- pass them into AppServices -----------------------------------
    old_services = """  final services = AppServices(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
    miniPlayer: miniPlayer,
  );"""
    new_services = """  final services = AppServices(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
    miniPlayer: miniPlayer,
    flags: flags,
    connectivity: connectivity,
  );

  // Flush any crash reports left from a previous session, now that there is a
  // client to send them with. Failures are non-fatal and keep the reports.
  if (connectivity.isOnline.value) {
    unawaited(ErrorReporter.instance.flush());
  }"""

    assert s.count(old_services) == 1, "services block not found"
    s = s.replace(old_services, new_services, 1)

    # `unawaited` needs dart:async.
    if "import 'dart:async';" not in s:
        s = "import 'dart:async';\n" + s

    io.open(MAIN, "w", encoding="utf-8", newline="").write(s)
    print("main.dart wired")


def patch_services() -> None:
    s = io.open(SERVICES, encoding="utf-8").read()

    if "feature_flags.dart" not in s:
        s = s.replace(
            "import 'config/app_config.dart';",
            "import 'config/app_config.dart';\n"
            "import 'config/feature_flags.dart';\n"
            "import 'state/connectivity_state.dart';",
            1,
        )

    s = s.replace(
        """    required this.settings,
    required this.miniPlayer,
  });""",
        """    required this.settings,
    required this.miniPlayer,
    required this.flags,
    required this.connectivity,
  });""",
        1,
    )

    s = s.replace(
        """  final AppSettings settings;
  final MiniPlayerState miniPlayer;
}""",
        """  final AppSettings settings;
  final MiniPlayerState miniPlayer;

  /// Runtime feature flags (remote → local → compile-time default).
  final FeatureFlags flags;

  /// Whether the backend is reachable right now.
  final ConnectivityState connectivity;
}""",
        1,
    )

    s = s.replace(
        "  MiniPlayerState get mini => dnk.miniPlayer;",
        "  MiniPlayerState get mini => dnk.miniPlayer;\n"
        "  FeatureFlags get flags => dnk.flags;\n"
        "  ConnectivityState get online => dnk.connectivity;\n"
        "\n"
        "  /// True when [flag] is enabled. Shorthand for the common call site.\n"
        "  bool flag(FeatureFlag f) => dnk.flags.isOn(f);",
        1,
    )

    io.open(SERVICES, "w", encoding="utf-8", newline="").write(s)
    print("AppServices wired")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    patch_main()
    patch_services()
