import 'dart:async';
import 'dart:io';

import 'package:dnk_radio/core/theme/day_phase.dart';
import 'package:dnk_radio/core/widgets/deferred_loader.dart';
import 'package:dnk_radio/features/auth/turnstile_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    DeferredModuleRegistry.resetForTesting();
  });

  test('DeferredModuleRegistry deduplicates concurrent loads and recovers from errors', () async {
    var calls = 0;
    final c = Completer<void>();

    final f1 = DeferredModuleRegistry.ensureLoaded('live_room', () {
      calls++;
      return c.future;
    });
    final f2 = DeferredModuleRegistry.ensureLoaded('live_room', () {
      calls++;
      return c.future;
    });
    expect(calls, 1);
    expect(DeferredModuleRegistry.isLoaded('live_room'), isFalse);

    c.complete();
    await Future.wait([f1, f2]);
    expect(DeferredModuleRegistry.isLoaded('live_room'), isTrue);

    // Subsequent call short-circuits without invoking loadLibrary again.
    await DeferredModuleRegistry.ensureLoaded('live_room', () async {
      calls++;
    });
    expect(calls, 1);

    // Failed load clears in-flight state so a retry succeeds.
    var flakyAttempts = 0;
    await expectLater(
      DeferredModuleRegistry.ensureLoaded('flaky_mod', () async {
        flakyAttempts++;
        throw StateError('chunk fetch 503');
      }),
      throwsA(isA<StateError>()),
    );
    expect(DeferredModuleRegistry.isLoaded('flaky_mod'), isFalse);

    await DeferredModuleRegistry.ensureLoaded('flaky_mod', () async {
      flakyAttempts++;
    });
    expect(flakyAttempts, 2);
    expect(DeferredModuleRegistry.isLoaded('flaky_mod'), isTrue);
  });

  testWidgets('DeferredModuleLoader shows skeleton, mounts child, and renders warm synchronously', (tester) async {
    final gate = Completer<void>();

    Widget wrap(Widget child) => DayPhaseScope(
          state: DayPhaseState.instance,
          child: MaterialApp(home: child),
        );

    await tester.pumpWidget(
      wrap(
        DeferredModuleLoader(
          moduleId: 'family_teams',
          label: 'Đang mở Gia tộc…',
          loadLibrary: () => gate.future,
          builder: (_) => const Scaffold(body: Text('Gia tộc Ready')),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('deferred-loading-family_teams')), findsOneWidget);
    expect(find.text('Gia tộc Ready'), findsNothing);

    gate.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Gia tộc Ready'), findsOneWidget);

    // Re-mounting a warm module renders synchronously on frame 0 with zero loading skeleton.
    await tester.pumpWidget(
      wrap(
        DeferredModuleLoader(
          moduleId: 'family_teams',
          label: 'Đang mở Gia tộc…',
          loadLibrary: () async => fail('must not reload already-warm module'),
          builder: (_) => const Scaffold(body: Text('Warm Mount OK')),
        ),
      ),
    );
    expect(find.text('Warm Mount OK'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('deferred-loading-family_teams')), findsNothing);
  });

  testWidgets('DeferredModuleLoader surfaces branded retry pane on chunk network failure', (tester) async {
    var attempt = 0;
    await tester.pumpWidget(
      DayPhaseScope(
        state: DayPhaseState.instance,
        child: MaterialApp(
          home: DeferredModuleLoader(
            moduleId: 'vip_chunk',
            label: 'Đặc quyền VIP',
            loadLibrary: () async {
              attempt++;
              if (attempt == 1) throw Exception('offline');
            },
            builder: (_) => const Scaffold(body: Text('VIP Loaded')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('deferred-error-vip_chunk')), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('deferred-retry-vip_chunk')));
    await tester.pump();
    await tester.pump();

    expect(find.text('VIP Loaded'), findsOneWidget);
    expect(attempt, 2);
  });

  testWidgets('DeferredModuleLoader(eager: true) renders synchronously on frame 0 without loading skeleton', (tester) async {
    var loadCalled = false;
    await tester.pumpWidget(
      DayPhaseScope(
        state: DayPhaseState.instance,
        child: MaterialApp(
          home: DeferredModuleLoader(
            moduleId: 'eager_mod',
            eager: true,
            label: 'Đang tải…',
            loadLibrary: () async {
              loadCalled = true;
            },
            builder: (_) => const Scaffold(body: Text('Eager Sync OK')),
          ),
        ),
      ),
    );

    expect(find.text('Eager Sync OK'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('deferred-loading-eager_mod')), findsNothing);
    expect(loadCalled, isFalse);
  });

  test('Static architecture guard: all 6 deferred pillars live exclusively in deferred_pillars_web.dart with ZERO deferred imports on native', () {
    final hubPath = 'lib/core/router/deferred_pillars_web.dart';
    final nativePath = 'lib/core/router/deferred_pillars_native.dart';
    final hubSrc = File(hubPath).readAsStringSync();
    for (final pillar in const [
      'pillar_shell.dart',
      'pillar_live.dart',
      'pillar_community.dart',
      'pillar_family.dart',
      'pillar_dm.dart',
      'pillar_wallet_vip.dart',
    ]) {
      final matches = RegExp("import\\s+'[^']*$pillar'\\s+deferred\\s+as\\s+\\w+;").allMatches(hubSrc).length;
      expect(
        matches,
        1,
        reason: '$pillar must be imported exactly once via `deferred as` in $hubPath',
      );
    }

    // Native mobile builds use eager imports so DeferredLoadException is impossible on Android/iOS.
    final deferredImportRe = RegExp(r'''import\s+['"][^'"]+['"]\s+deferred\s+as\s+\w+;''');
    expect(
      deferredImportRe.hasMatch(File(nativePath).readAsStringSync()),
      isFalse,
      reason: '$nativePath must NOT declare any `deferred as` imports',
    );

    // Dart2JS critical guard: NO other file under lib/ may declare `deferred as`.
    // Duplicate cross-file `deferred as` prefixes sharing a moduleId cause
    // synchronous DeferredLoadException inside build() on compiled Flutter Web!
    final allDartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in allDartFiles) {
      final norm = file.path.replaceAll('\\', '/');
      if (norm == hubPath) continue;
      final content = file.readAsStringSync();
      expect(
        deferredImportRe.hasMatch(content),
        isFalse,
        reason: '$norm must NOT declare its own `deferred as` import; route through DeferredPillars instead',
      );
    }

    final appSrc = File('lib/app.dart').readAsStringSync();
    expect(
      appSrc.contains('deferred_pillars.dart'),
      isTrue,
      reason: 'app.dart must load shell pillar through DeferredPillars',
    );
    expect(
      appSrc.contains('reading_girl_scene.dart'),
      isFalse,
      reason: 'reading_girl_scene.dart must not be eagerly imported in app.dart',
    );
  });

  test('AndroidManifest binds anti-MITM network_security_config and release hardening flags', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:networkSecurityConfig="@xml/network_security_config"'));
    expect(manifest, contains('android:usesCleartextTraffic="false"'));
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:fullBackupContent="false"'));
  });

  test('TurnstileBridge resolves cleanly as safe no-op on non-web VM', () async {
    expect(TurnstileBridge.currentToken, isEmpty);
    final rendered = await TurnstileBridge.render(
      siteKey: '0x4AAAAAAATestKey12345',
      action: 'login',
    );
    expect(rendered, isFalse);
    TurnstileBridge.reset();
    TurnstileBridge.destroy();
  });

  testWidgets('DeferredModuleLoader auto-retries chunk error once and triggers stale-bundle recovery callback', (tester) async {
    var attempts = 0;
    var recovered = 0;

    await tester.pumpWidget(
      DayPhaseScope(
        state: DayPhaseState.instance,
        child: MaterialApp(
          home: DeferredModuleLoader(
            moduleId: 'shell_heal_ok',
            label: 'Đang mở DNK Radio…',
            enableStaleRecoveryInTest: true,
            onRecoverStaleBundle: ({bool force = false}) async {
              recovered++;
              return false;
            },
            loadLibrary: () async {
              attempts++;
              if (attempts == 1) {
                throw StateError('DeferredLoadException: loading main.dart.js_1.part.js failed');
              }
            },
            builder: (_) => const Scaffold(body: Text('Healed Shell Ready')),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pump();
    await tester.pump();

    expect(attempts, 2);
    expect(recovered, 0);
    expect(find.text('Healed Shell Ready'), findsOneWidget);

    // Persistent chunk failure invokes stale recovery once; when rate-limited (returns false),
    // it renders the branded retry pane with hard-reload action.
    await tester.pumpWidget(
      DayPhaseScope(
        state: DayPhaseState.instance,
        child: MaterialApp(
          home: DeferredModuleLoader(
            moduleId: 'shell_heal_fail',
            label: 'Đang mở DNK Radio…',
            enableStaleRecoveryInTest: true,
            onRecoverStaleBundle: ({bool force = false}) async {
              recovered++;
              return false;
            },
            loadLibrary: () async {
              throw StateError('DeferredLoadException: chunk 404');
            },
            builder: (_) => const Scaffold(body: Text('Never')),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pump();
    await tester.pump();

    expect(recovered, 1);
    expect(find.byKey(const ValueKey<String>('deferred-hard-reload-shell_heal_fail')), findsOneWidget);
  });

  test('Web boot scripts enforce zero inline JS and expose SW + LiveKit audio recovery hooks', () {
    final indexHtml = File('web/index.html').readAsStringSync();
    final downloadHtml = File('web/download.html').readAsStringSync();
    final webPlatformJs = File('web/web-platform.js').readAsStringSync();
    final splashHideJs = File('web/splash-hide.js').readAsStringSync();

    // Strict CSP: zero inline <script> blocks (every script tag must carry src=).
    final inlineScriptRe = RegExp(r'<script(?![^>]*\bsrc=)[^>]*>', caseSensitive: false);
    final inlineHandlerRe = RegExp(r'\son[a-z]+\s*=', caseSensitive: false);
    expect(inlineScriptRe.hasMatch(indexHtml), isFalse, reason: 'web/index.html must not contain inline scripts');
    expect(inlineHandlerRe.hasMatch(indexHtml), isFalse, reason: 'web/index.html must not contain inline on* handlers');
    expect(inlineScriptRe.hasMatch(downloadHtml), isFalse, reason: 'web/download.html must not contain inline scripts');
    expect(inlineHandlerRe.hasMatch(downloadHtml), isFalse, reason: 'web/download.html must not contain inline on* handlers');

    expect(webPlatformJs, contains('purgeStaleServiceWorkersAndCaches'));
    expect(webPlatformJs, contains('recoverFromStaleBundle'));
    expect(webPlatformJs, contains('unlockLiveKitAudio'));
    expect(webPlatformJs, contains('setLiveKitAudioOutput'));
    expect(splashHideJs, contains('recoverFromStaleBundle'));
  });
}
