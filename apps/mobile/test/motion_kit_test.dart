import 'package:dnk_radio/core/widgets/motion_kit.dart';
import 'package:dnk_radio/core/widgets/premium_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for the wave-2 motion kit.
///
/// Every widget is checked in three ways:
///  1. it renders its child (no layout exception) inside a realistic app shell;
///  2. the **reduce-motion** path renders statically — this is the a11y
///     requirement and the one most likely to regress silently;
///  3. it survives being torn down mid-animation without a leaked controller
///     (`flutter_test` fails the test automatically when a Ticker is still
///     active at the end of the test, so a missing `dispose` surfaces here).
void main() {
  /// Pumps [child] inside a MaterialApp with the app's dark theme, optionally
  /// with the OS reduce-motion flag set.
  Widget host(Widget child, {bool reduceMotion = false, Size? size}) {
    return MediaQuery(
      data: MediaQueryData(
        size: size ?? const Size(400, 800),
        disableAnimations: reduceMotion,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  group('MorphCard', () {
    testWidgets('renders collapsed and expanded', (tester) async {
      for (final expanded in <bool>[false, true]) {
        await tester.pumpWidget(host(
          MorphCard(expanded: expanded, child: const Text('morph')),
        ));
        await tester.pumpAndSettle();
        expect(find.text('morph'), findsOneWidget);
      }
    });

    testWidgets('morphs when expanded flips', (tester) async {
      await tester.pumpWidget(host(
        const MorphCard(expanded: false, child: Text('body')),
      ));
      await tester.pumpAndSettle();

      await tester.pumpWidget(host(
        const MorphCard(expanded: true, child: Text('body')),
      ));
      // Mid-flight the implicit animations are running.
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('body'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('renders without animation under reduce motion', (tester) async {
      await tester.pumpWidget(host(
        const MorphCard(expanded: true, child: Text('calm')),
        reduceMotion: true,
      ));
      await tester.pump();
      expect(find.text('calm'), findsOneWidget);
    });

    testWidgets('tap fires the callback', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        MorphCard(onTap: () => taps++, child: const Text('tap me')),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tap me'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  });

  group('SpringRoute', () {
    testWidgets('pushes a page and settles', (tester) async {
      await tester.pumpWidget(host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => SpringRoute.push<void>(
              context,
              (_) => const Scaffold(body: Text('pushed')),
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('pushed'), findsOneWidget);
    });

    testWidgets('has sane durations', (tester) async {
      final route = SpringRoute<void>(builder: (_) => const SizedBox.shrink());
      expect(route.duration, const Duration(milliseconds: 340));
      expect(route.reverseDuration, const Duration(milliseconds: 240));
      expect(route.fromScale, lessThan(1.0));
    });
  });

  group('HeroFrame', () {
    testWidgets('wraps its child in a Hero', (tester) async {
      await tester.pumpWidget(host(
        HeroFrame(
          tag: 'hero-1',
          child: Container(width: 60, height: 60, color: Colors.amber),
        ),
      ));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(HeroFrame), matching: find.byType(Hero)),
        findsOneWidget,
      );
    });
  });

  group('RippleRing', () {
    testWidgets('emits a ripple on tap and cleans it up', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        RippleRing(
          onTap: () => taps++,
          maxRadius: 30,
          child: const SizedBox(width: 80, height: 40, child: Text('ripple')),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ripple'));
      await tester.pump(); // start the ripple controller
      await tester.pump(const Duration(milliseconds: 100));
      expect(taps, 1);

      // Let the ring finish; it must remove and dispose itself.
      await tester.pumpAndSettle();
    });

    testWidgets('no ripple under reduce motion but the tap still fires',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        RippleRing(
          onTap: () => taps++,
          child: const SizedBox(width: 80, height: 40, child: Text('calm')),
        ),
        reduceMotion: true,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('calm'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  });

  group('BounceTap', () {
    testWidgets('tap fires and the overshoot settles', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        BounceTap(
          onTap: () => taps++,
          child: const SizedBox(width: 90, height: 44, child: Text('bounce')),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('bounce'));
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('is static under reduce motion', (tester) async {
      await tester.pumpWidget(host(
        const BounceTap(child: Text('static')),
        reduceMotion: true,
      ));
      await tester.pumpAndSettle();
      expect(find.text('static'), findsOneWidget);
    });

    testWidgets('disposes cleanly when removed mid-bounce', (tester) async {
      await tester.pumpWidget(host(
        BounceTap(onTap: () {}, child: const Text('gone')),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('gone'));
      await tester.pump(const Duration(milliseconds: 60));
      // Remove the widget while its release animation is still running: a
      // leaked controller would trip the test framework's ticker check.
      await tester.pumpWidget(host(const Text('replaced')));
      await tester.pumpAndSettle();
      expect(find.text('replaced'), findsOneWidget);
    });
  });

  group('ShimmerGrid / ShimmerList', () {
    testWidgets('ShimmerGrid renders the requested tiles', (tester) async {
      await tester.pumpWidget(host(
        SizedBox(
          width: 360,
          height: 600,
          child: const ShimmerGrid(count: 4, crossAxisCount: 2, shrinkWrap: false),
        ),
      ));
      await tester.pump();
      expect(find.byType(DnkShimmer), findsWidgets);
      // The shimmer controllers repeat forever, so `pumpAndSettle` would time
      // out by design; tear the tree down explicitly instead.
      await tester.pumpWidget(host(const Text('done')));
    });

    testWidgets('ShimmerList renders the requested rows', (tester) async {
      await tester.pumpWidget(host(
        const ShimmerList(count: 3, lines: 2),
      ));
      await tester.pump();
      // Per row: 1 leading block + 2 text lines = 3 shimmer blocks; 3 rows.
      expect(find.byType(DnkShimmer), findsNWidgets(9));
      await tester.pumpWidget(host(const Text('done')));
    });
  });

  group('KenBurns', () {
    testWidgets('renders and animates', (tester) async {
      await tester.pumpWidget(host(
        const SizedBox(
          width: 200,
          height: 120,
          child: KenBurns(child: ColoredBox(color: Colors.teal)),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(KenBurns), findsOneWidget);
      // Infinite repeat: tear down rather than settle.
      await tester.pumpWidget(host(const Text('done')));
    });

    testWidgets('static under reduce motion', (tester) async {
      await tester.pumpWidget(host(
        const SizedBox(
          width: 200,
          height: 120,
          child: KenBurns(child: ColoredBox(color: Colors.teal)),
        ),
        reduceMotion: true,
      ));
      await tester.pumpAndSettle();
      expect(find.byType(KenBurns), findsOneWidget);
    });
  });

  group('FollowMorphButton', () {
    testWidgets('shows the follow label and toggles', (tester) async {
      bool? next;
      await tester.pumpWidget(host(
        FollowMorphButton(following: false, onChanged: (v) => next = v),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Theo dõi'), findsOneWidget);

      await tester.tap(find.text('Theo dõi'));
      await tester.pumpAndSettle();
      expect(next, isTrue);
    });

    testWidgets('shows the following label when following', (tester) async {
      await tester.pumpWidget(host(
        FollowMorphButton(following: true, onChanged: (_) {}),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Đang theo dõi'), findsOneWidget);
    });

    testWidgets('morphs between states without throwing', (tester) async {
      await tester.pumpWidget(host(
        FollowMorphButton(following: false, onChanged: (_) {}),
      ));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(
        FollowMorphButton(following: true, onChanged: (_) {}),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Đang theo dõi'), findsOneWidget);
    });

    testWidgets('is disabled without a callback', (tester) async {
      await tester.pumpWidget(host(
        const FollowMorphButton(following: false),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Theo dõi'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('CountPop', () {
    testWidgets('pops when the value changes', (tester) async {
      await tester.pumpWidget(host(
        const CountPop(value: 1, child: Text('1')),
      ));
      await tester.pumpAndSettle();

      await tester.pumpWidget(host(
        const CountPop(value: 2, child: Text('2')),
      ));
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('2'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('static under reduce motion', (tester) async {
      await tester.pumpWidget(host(
        const CountPop(value: 7, child: Text('7')),
        reduceMotion: true,
      ));
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
    });
  });

  group('ArchRefreshIndicatorVisual', () {
    testWidgets('paints at rest and while spinning', (tester) async {
      await tester.pumpWidget(host(
        const ArchRefreshIndicatorVisual(progress: 0.6),
      ));
      await tester.pump();
      expect(find.byType(ArchRefreshIndicatorVisual), findsOneWidget);

      await tester.pumpWidget(host(
        const ArchRefreshIndicatorVisual(progress: 1, spinning: true),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Spinning repeats forever: tear down instead of settling.
      await tester.pumpWidget(host(const Text('done')));
    });

    testWidgets('does not spin under reduce motion', (tester) async {
      await tester.pumpWidget(host(
        const ArchRefreshIndicatorVisual(progress: 1, spinning: true),
        reduceMotion: true,
      ));
      await tester.pumpAndSettle();
      expect(find.byType(ArchRefreshIndicatorVisual), findsOneWidget);
    });
  });

  group('kit helpers', () {
    testWidgets('kitReduceMotion reflects the MediaQuery flag', (tester) async {
      late bool reduced;
      await tester.pumpWidget(host(
        Builder(builder: (context) {
          reduced = kitReduceMotion(context);
          return const SizedBox.shrink();
        }),
        reduceMotion: true,
      ));
      expect(reduced, isTrue);

      await tester.pumpWidget(host(
        Builder(builder: (context) {
          reduced = kitReduceMotion(context);
          return const SizedBox.shrink();
        }),
      ));
      expect(reduced, isFalse);
    });
  });

  group('no leaked tickers', () {
    testWidgets('mounting every widget then tearing down leaves no ticker',
        (tester) async {
      await tester.pumpWidget(host(
        SingleChildScrollView(
          child: Column(
            children: [
              const MorphCard(expanded: true, child: Text('a')),
              const RippleRing(child: Text('b')),
              const BounceTap(child: Text('c')),
              const ShimmerList(count: 2),
              const KenBurns(child: SizedBox(width: 40, height: 40)),
              FollowMorphButton(following: true, onChanged: (_) {}),
              const CountPop(value: 3, child: Text('d')),
            ],
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Replacing the whole tree disposes every controller above. The test
      // framework fails on its own if any Ticker is still active.
      await tester.pumpWidget(host(const Text('empty')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
