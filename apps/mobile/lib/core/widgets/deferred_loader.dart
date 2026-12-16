import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../platform/web_platform_bridge.dart';
import '../theme/app_colors.dart';
import '../theme/day_phase.dart';

/// Tracks which deferred Dart feature modules have already been fetched so
/// repeated visits to a tab or route mount synchronously on frame 0 with zero
/// loading flash, while deduplicating concurrent `loadLibrary()` calls.
abstract final class DeferredModuleRegistry {
  static final Set<String> _loaded = <String>{};
  static final Map<String, Future<void>> _inFlight = <String, Future<void>>{};

  /// True once [moduleId] has completed `loadLibrary()` in this session.
  static bool isLoaded(String moduleId) => _loaded.contains(moduleId);

  /// Read-only snapshot of loaded module ids (useful for diagnostics & tests).
  static Set<String> get loadedModules => Set<String>.unmodifiable(_loaded);

  /// Ensures [moduleId] is loaded exactly once, deduplicating parallel callers
  /// and automatically clearing failed attempts so a retry can succeed cleanly.
  static Future<void> ensureLoaded(
    String moduleId,
    Future<void> Function() loadLibrary,
  ) {
    if (_loaded.contains(moduleId)) return Future<void>.value();
    final existing = _inFlight[moduleId];
    if (existing != null) return existing;

    final future = Future<void>.sync(loadLibrary).then((_) {
      _loaded.add(moduleId);
      _inFlight.remove(moduleId);
    }).catchError((Object err, StackTrace st) {
      _inFlight.remove(moduleId);
      Error.throwWithStackTrace(err, st);
    });
    _inFlight[moduleId] = future;
    return future;
  }

  /// Clears cached load status for [moduleId] so a subsequent retry re-runs
  /// `loadLibrary()`.
  static void invalidate(String moduleId) {
    _loaded.remove(moduleId);
    _inFlight.remove(moduleId);
  }

  /// Clears all cached deferred module states (used on hard error recovery).
  static void invalidateAll() {
    _loaded.clear();
    _inFlight.clear();
  }

  @visibleForTesting
  static void resetForTesting() {
    _loaded.clear();
    _inFlight.clear();
  }
}

/// Zero-jank lazy loader for Dart `deferred as` feature modules on Flutter Web
/// (and instant passthrough on native mobile).
///
/// - Deduplicates in-flight `loadLibrary()` calls via [DeferredModuleRegistry].
/// - Renders [builder] synchronously on frame 0 if [moduleId] is already warm.
/// - Displays a sleek DNK obsidian-gold loading skeleton while the `.part.js`
///   chunk downloads.
/// - Recovers gracefully on network flakiness with an explicit retry action.
class DeferredModuleLoader extends StatefulWidget {
  const DeferredModuleLoader({
    super.key,
    required this.moduleId,
    required this.loadLibrary,
    required this.builder,
    this.label,
    this.compact = false,
    this.eager = false,
    @visibleForTesting this.onRecoverStaleBundle,
    @visibleForTesting this.enableStaleRecoveryInTest = false,
  });

  final String moduleId;
  final Future<void> Function() loadLibrary;
  final WidgetBuilder builder;
  final String? label;

  /// When true (e.g. drawer or inline pane), omits the outer [Scaffold] wrapper.
  final bool compact;

  /// When true (native mobile builds), mounts synchronously on frame 0 with zero
  /// async loading pass.
  final bool eager;

  /// Test seam for verifying stale chunk recovery without a browser runtime.
  final Future<bool> Function({bool force})? onRecoverStaleBundle;

  /// Enables automatic stale-bundle recovery in VM widget tests.
  final bool enableStaleRecoveryInTest;

  @override
  State<DeferredModuleLoader> createState() => _DeferredModuleLoaderState();
}

class _DeferredModuleLoaderState extends State<DeferredModuleLoader> {
  late bool _ready;
  bool _reloadingAfterMiss = false;
  bool _recoveringBundle = false;
  Object? _error;

  bool get _supportsStaleRecovery => kIsWeb || widget.enableStaleRecoveryInTest;

  Future<bool> _recoverStaleBundle({bool force = false}) {
    final hook = widget.onRecoverStaleBundle;
    if (hook != null) return hook(force: force);
    return WebPlatformBridge.recoverFromStaleBundle(force: force);
  }

  static bool _isDeferredChunkError(Object err) {
    if (err is DeferredLoadException) return true;
    final msg = '$err'.toLowerCase();
    return msg.contains('deferred') ||
        msg.contains('part.js') ||
        msg.contains('script') ||
        msg.contains('chunk');
  }

  @override
  void initState() {
    super.initState();
    _ready = widget.eager || DeferredModuleRegistry.isLoaded(widget.moduleId);
    if (!_ready) {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant DeferredModuleLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moduleId != widget.moduleId || oldWidget.eager != widget.eager) {
      _error = null;
      _reloadingAfterMiss = false;
      _recoveringBundle = false;
      _ready = widget.eager || DeferredModuleRegistry.isLoaded(widget.moduleId);
      if (!_ready) {
        unawaited(_load());
      }
    }
  }

  Future<void> _load({bool fromDeferredException = false}) async {
    final targetId = widget.moduleId;
    if (mounted && _error != null) {
      setState(() => _error = null);
    }
    try {
      await DeferredModuleRegistry.ensureLoaded(targetId, widget.loadLibrary);
      if (!mounted || widget.moduleId != targetId) return;
      setState(() {
        _ready = true;
        _reloadingAfterMiss = false;
        _recoveringBundle = false;
        _error = null;
      });
    } catch (err) {
      if (!mounted || widget.moduleId != targetId) return;
      if (_supportsStaleRecovery && !fromDeferredException) {
        // One brief automatic retry absorbs transient 502/network blips.
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (!mounted || widget.moduleId != targetId) return;
        try {
          DeferredModuleRegistry.invalidate(targetId);
          await DeferredModuleRegistry.ensureLoaded(targetId, widget.loadLibrary);
          if (!mounted || widget.moduleId != targetId) return;
          setState(() {
            _ready = true;
            _reloadingAfterMiss = false;
            _recoveringBundle = false;
            _error = null;
          });
          return;
        } catch (retryErr) {
          if (!mounted || widget.moduleId != targetId) return;
          if (_isDeferredChunkError(err) || _isDeferredChunkError(retryErr)) {
            setState(() => _recoveringBundle = true);
            final reloading = await _recoverStaleBundle(force: false);
            if (!mounted || widget.moduleId != targetId) return;
            if (reloading) return;
          }
          setState(() {
            _ready = false;
            _reloadingAfterMiss = false;
            _recoveringBundle = false;
            _error = retryErr;
          });
          return;
        }
      }
      if (_supportsStaleRecovery &&
          (fromDeferredException || _isDeferredChunkError(err))) {
        setState(() => _recoveringBundle = true);
        final reloading = await _recoverStaleBundle(force: false);
        if (!mounted || widget.moduleId != targetId) return;
        if (reloading) return;
      }
      setState(() {
        _ready = false;
        _reloadingAfterMiss = false;
        _recoveringBundle = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      try {
        return widget.builder(context);
      } on DeferredLoadException {
        // Defense-in-depth: if dart2js ever reports an unloaded deferred prefix
        // (e.g. stale chunk mismatch across deploy), invalidate and reload
        // cleanly instead of tripping Flutter's global ErrorWidget fallback.
        DeferredModuleRegistry.invalidate(widget.moduleId);
        if (!_reloadingAfterMiss) {
          _reloadingAfterMiss = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _ready = false);
              unawaited(_load(fromDeferredException: true));
            }
          });
        }
      }
    }

    final palette = DayPhaseScope.paletteOf(context);
    final body = _error != null && !_recoveringBundle
        ? _DeferredErrorPane(
            moduleId: widget.moduleId,
            label: widget.label,
            onRetry: () => unawaited(_load()),
            showHardReload: _supportsStaleRecovery,
            onHardReload: () => unawaited(_recoverStaleBundle(force: true)),
          )
        : _DeferredLoadingPane(
            moduleId: widget.moduleId,
            label: _recoveringBundle
                ? 'Đang cập nhật phiên bản mới nhất…'
                : widget.label,
          );

    if (widget.compact) {
      return ColoredBox(color: palette.ink, child: body);
    }

    return Scaffold(
      backgroundColor: palette.ink,
      body: SafeArea(child: body),
    );
  }
}

class _DeferredLoadingPane extends StatelessWidget {
  const _DeferredLoadingPane({
    required this.moduleId,
    this.label,
  });

  final String moduleId;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      key: ValueKey<String>('deferred-loading-$moduleId'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DnkColors.gold.withValues(alpha: 0.08),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.36),
                  width: 1.2,
                ),
              ),
              padding: const EdgeInsets.all(14),
              child: const CircularProgressIndicator(
                strokeWidth: 2.2,
                color: DnkColors.gold,
              ),
            ),
            if (label != null && label!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                label!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: DnkColors.textPrimary.withValues(alpha: 0.84),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeferredErrorPane extends StatelessWidget {
  const _DeferredErrorPane({
    required this.moduleId,
    required this.onRetry,
    this.label,
    this.showHardReload = false,
    this.onHardReload,
  });

  final String moduleId;
  final VoidCallback onRetry;
  final String? label;
  final bool showHardReload;
  final VoidCallback? onHardReload;

  @override
  Widget build(BuildContext context) {
    return Center(
      key: ValueKey<String>('deferred-error-$moduleId'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: DnkColors.surface2.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.30)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, color: DnkColors.gold, size: 32),
              const SizedBox(height: 12),
              Text(
                label != null && label!.isNotEmpty
                    ? 'Không tải được $label'
                    : 'Không tải được mô-đun',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: DnkColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Kiểm tra kết nối mạng rồi chạm Thử lại.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: DnkColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: ValueKey<String>('deferred-retry-$moduleId'),
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: DnkColors.gold,
                  foregroundColor: DnkColors.ink,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Thử lại'),
              ),
              if (showHardReload || kIsWeb) ...[
                const SizedBox(height: 8),
                TextButton(
                  key: ValueKey<String>('deferred-hard-reload-$moduleId'),
                  onPressed: onHardReload ?? WebPlatformBridge.reloadPage,
                  child: const Text(
                    'Tải lại phiên bản mới nhất',
                    style: TextStyle(color: DnkColors.gold, fontSize: 12.5),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
