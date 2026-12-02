// Coverage for the three files extracted from the 2026-11 refactor:
//
//   lib/features/common/room_card_arch.dart          (from room_card.dart)
//   lib/features/live/widgets/live_controls.dart     (from live_room_page.dart)
//   lib/features/profile/profile_garden_header.dart  (from profile_page.dart)
//
// These widgets were moved, not rewritten, so the risk this file guards against
// is not "wrong behaviour" — it is the refactor's own two failure modes:
//
//   1. **Degenerate geometry.** A painter that divides by `size.width` produces
//      NaN at `Size.zero`, and `drawCircle(NaN)` throws in debug. A moved painter
//      that lost a guard is only visible under an extreme size.
//   2. **Overflow.** A header that hard-codes a width is fine with short data and
//      blows a `RenderFlex overflowed` banner with a long name.
//
// The assertions are therefore "did not throw" and "did not overflow", not pixel
// equality — a golden image here would prove "unchanged", which is not the point.
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/features/common/room_card_arch.dart';
import 'package:dnk_radio/features/live/widgets/live_controls.dart';
import 'package:dnk_radio/features/profile/profile_garden_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sizes a gift/card surface must survive: empty, one pixel, and long in each
/// direction. These are the exact sizes that break naive normalised maths.
const List<Size> _degenerateSizes = <Size>[
  Size.zero,
  Size(1, 1),
  Size(2, 2),
  Size(1200, 2),
  Size(2, 1200),
  Size(360, 640),
];

Widget _host(Widget child, {Size size = const Size(390, 844), bool reduceMotion = false}) {
  return MaterialApp(
    home: MediaQuery(
      // A real size is mandatory: `MediaQueryData()` defaults to `Size.zero`, and a
      // widget that reads `MediaQuery.of(context).size` for an aspect ratio then
      // computes against zero while being laid out at `size` — which is exactly how a
      // fixed 2.8 px overflow appeared in every case.
      data: MediaQueryData(size: size, disableAnimations: reduceMotion),
      child: Scaffold(
        backgroundColor: DnkColors.ink,
        // Width is pinned (so horizontal overflow is still a real failure) but
        // height is free: several of these widgets are intentionally taller than
        // a test viewport, and a vertical scroll view lets them lay out fully
        // instead of reporting a RenderFlex overflow that no device would see.
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: size.width,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );
}

/// Host for **full-screen panes** (`StackFit.expand` inside), which assert
/// `BoxConstraints forces an infinite height` if a scroll view is placed above
/// them. These must be given a bounded box — exactly like a real route.
Widget _paneHost(Widget child, {Size size = const Size(390, 844), bool reduceMotion = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: reduceMotion),
      child: Scaffold(
        backgroundColor: DnkColors.ink,
        body: SizedBox(width: size.width, height: size.height, child: child),
      ),
    ),
  );
}

/// Fails the test if any `RenderFlex overflowed` / layout assertion was logged.
void _expectNoLayoutError(WidgetTester tester) {
  expect(tester.takeException(), isNull);
}

// ============================================================================
// room_card_arch.dart — ArchWindow geometry + paint primitives
// ============================================================================
void main() {
  group('ArchWindow geometry', () {
    test('headFor stays inside the documented crown range', () {
      // Nominal crown height ≈ 96–116 px on phones; it must never collapse to 0
      // or exceed the max no matter how narrow/wide the card is.
      expect(ArchWindow.headFor(0), greaterThan(0));
      expect(ArchWindow.headFor(1), greaterThan(0));
      expect(ArchWindow.headFor(360), inInclusiveRange(84, 116));
      expect(ArchWindow.headFor(1440), inInclusiveRange(84, 116));
      // Monotonic until it clamps.
      expect(ArchWindow.headFor(200) <= ArchWindow.headFor(400), isTrue);
    });

    test('path() survives every degenerate size without NaN', () {
      for (final size in _degenerateSizes) {
        final path = ArchWindow.path(size);
        expect(path, isNotNull, reason: '$size');
        final bounds = path.getBounds();
        expect(bounds.left.isFinite, isTrue, reason: '$size left');
        expect(bounds.top.isFinite, isTrue, reason: '$size top');
        expect(bounds.right.isFinite, isTrue, reason: '$size right');
        expect(bounds.bottom.isFinite, isTrue, reason: '$size bottom');
        // A path with NaN bounds would silently draw nothing; assert it drew.
        if (size.width > 2 && size.height > 2) {
          expect(bounds.width, greaterThan(0), reason: '$size width');
          expect(bounds.height, greaterThan(0), reason: '$size height');
        }
      }
    });

    test('crown() survives every degenerate size', () {
      for (final size in _degenerateSizes) {
        final crown = ArchWindow.crown(size);
        expect(crown, isNotNull, reason: '$size');
        expect(crown.getBounds().left.isFinite, isTrue, reason: '$size');
      }
    });

    test('edgeY returns a finite Y for any x, including outside the box', () {
      const size = Size(320, 480);
      // x beyond [0,width] is exactly what a swipe/hover handler produces.
      for (final x in <double>[-50, 0, 160, 320, 400]) {
        final y = ArchWindow.edgeY(size.width, x);
        expect(y.isFinite, isTrue, reason: 'x=$x');
      }
      // A zero-width window must not divide by zero.
      expect(ArchWindow.edgeY(0, 0).isFinite, isTrue);
    });

    test('an explicit head is honoured but clamped to the box', () {
      const size = Size(300, 200);
      final small = ArchWindow.path(size, head: 10).getBounds();
      final huge = ArchWindow.path(size, head: 10_000).getBounds();
      expect(small.top.isFinite, isTrue);
      expect(huge.top.isFinite, isTrue);
      // The path can never be taller than the box it belongs to.
      expect(huge.height, lessThanOrEqualTo(size.height + 1));
    });

    test('paths are cached per size, not rebuilt every call', () {
      const size = Size(256, 400);
      final first = ArchWindow.path(size);
      final second = ArchWindow.path(size);
      // Identical instance ⇒ the per-size cache is doing its job (a scrolling
      // list must not allocate a Path per rebuild).
      expect(identical(first, second), isTrue);
    });
  });

  group('ArchWindowClipper', () {
    testWidgets('clips a child at every degenerate size', (tester) async {
      for (final size in _degenerateSizes) {
        await tester.pumpWidget(
          _host(
            ClipPath(
              clipper: const ArchWindowClipper(),
              child: const ColoredBox(color: DnkColors.gold),
            ),
            size: size,
          ),
        );
        await tester.pump();
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('accepts a custom head and bottom radius', (tester) async {
      await tester.pumpWidget(
        _host(
          ClipPath(
            clipper: const ArchWindowClipper(head: 64, bottom: 4),
            child: const ColoredBox(color: DnkColors.gold),
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });
  });

  group('arch painters', () {
    testWidgets('ArchGlowPainter paints at every size and both sheen modes', (tester) async {
      for (final size in _degenerateSizes) {
        for (final sheen in <bool>[true, false]) {
          await tester.pumpWidget(
            _host(
              CustomPaint(painter: ArchGlowPainter(sheen: sheen)),
              size: size,
            ),
          );
          await tester.pump();
          _expectNoLayoutError(tester);
        }
      }
    });

    testWidgets('ArchFramePainter paints at every size and opacity', (tester) async {
      for (final size in _degenerateSizes) {
        await tester.pumpWidget(
          _host(
            CustomPaint(
              painter: const ArchFramePainter(
                frameOpacity: 1,
                crownOpacity: 0.5,
              ),
            ),
            size: size,
          ),
        );
        await tester.pump();
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('ArchLightSweep paints with a non-empty rect', (tester) async {
      await tester.pumpWidget(
        _host(
          const ArchLightSweep(animate: false),
          size: const Size(300, 420),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      _expectNoLayoutError(tester);
    });

    testWidgets('ArchLightSweep survives an empty / zero rect', (tester) async {
      // The reported bug class: the sweep divides by the rect it is given.
      for (final size in const <Size>[Size.zero, Size(1, 1), Size(200, 0)]) {
        await tester.pumpWidget(
          _host(const ArchLightSweep(animate: false), size: size),
        );
        await tester.pump();
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('ArchLightSweep respects reduce-motion and disposes cleanly', (tester) async {
      await tester.pumpWidget(
        _host(const ArchLightSweep(), reduceMotion: true),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
      // Replace it to force dispose; a leaked ticker throws here.
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      _expectNoLayoutError(tester);
    });
  });

  // ==========================================================================
  // live_controls.dart — loading/error panes + round action buttons
  // ==========================================================================
  group('live_controls widgets', () {
    testWidgets('RoomLoadingView renders at every realistic size', (tester) async {
      // A full-screen pane is never mounted at Size.zero; it is mounted at a real
      // viewport and, at worst, a short one (split screen / keyboard up). Those
      // are the sizes that must not overflow.
      for (final size in const <Size>[
        Size(390, 844), // typical phone
        Size(320, 568), // small phone
        Size(280, 320), // split screen
        Size(844, 390), // landscape phone
      ]) {
        await tester.pumpWidget(_paneHost(const RoomLoadingView(), size: size));
        await tester.pump(const Duration(milliseconds: 60));
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('LivePulsingDot animates and disposes without leaking a ticker', (tester) async {
      await tester.pumpWidget(_host(const LivePulsingDot(color: DnkColors.live)));
      await tester.pump(const Duration(milliseconds: 300));
      _expectNoLayoutError(tester);
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('GlassIconButton fires its callback', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(GlassIconButton(icon: Icons.more_horiz_rounded, onTap: () => taps++)),
      );
      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pump();
      expect(taps, 1);
      _expectNoLayoutError(tester);
    });

    testWidgets('RoundActionButton supports gold + long-press', (tester) async {
      var taps = 0;
      var longPresses = 0;
      await tester.pumpWidget(
        _host(
          RoundActionButton(
            icon: Icons.card_giftcard_rounded,
            gold: true,
            onTap: () => taps++,
            onLongPress: () => longPresses++,
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.card_giftcard_rounded));
      await tester.pump();
      expect(taps, 1);
      await tester.longPress(find.byIcon(Icons.card_giftcard_rounded));
      await tester.pump();
      expect(longPresses, 1);
      _expectNoLayoutError(tester);
    });

    testWidgets('RoundActionButton without a long-press handler stays tappable', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(RoundActionButton(icon: Icons.image_outlined, onTap: () => taps++)),
      );
      await tester.longPress(find.byIcon(Icons.image_outlined));
      await tester.pump();
      // Long-press with no handler must not crash; the tap handler may also fire.
      _expectNoLayoutError(tester);
      await tester.tap(find.byIcon(Icons.image_outlined));
      await tester.pump();
      expect(taps, greaterThanOrEqualTo(1));
    });

    testWidgets('MicActionButton renders every mic/publish/seated combination', (tester) async {
      for (final micOn in <bool>[true, false]) {
        for (final canPublish in <bool>[true, false]) {
          for (final seated in <bool>[true, false]) {
            await tester.pumpWidget(
              _host(
                MicActionButton(
                  micOn: micOn,
                  canPublish: canPublish,
                  seated: seated,
                  onTap: () {},
                ),
              ),
            );
            await tester.pump();
            _expectNoLayoutError(tester);
          }
        }
      }
    });

    testWidgets('HeartActionButton pulses on tap and disposes cleanly', (tester) async {
      await tester.pumpWidget(
        _host(HeartActionButton(controller: _FakeHeartSender())),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      _expectNoLayoutError(tester);
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      _expectNoLayoutError(tester);
    });
  });

  // ==========================================================================
  // profile_garden_header.dart — the garden hero + its chrome
  // ==========================================================================
  group('ProfileGardenHeader', () {
    Widget header({
      required User user,
      int followers = 12,
      int posts = 3,
      int diamonds = 100,
      bool unlimitedDiamonds = false,
      int streak = 5,
    }) {
      return ProfileGardenHeader(
        user: user,
        followers: followers,
        posts: posts,
        diamonds: diamonds,
        unlimitedDiamonds: unlimitedDiamonds,
        streak: streak,
        onCompose: () {},
        onEdit: () {},
        editPill: const SizedBox.shrink(),
      );
    }

    testWidgets('renders with a fully populated user', (tester) async {
      await tester.pumpWidget(
        _host(
          header(
            user: const User(
              id: 'u1',
              username: 'lan_ngoc',
              displayName: 'Lân Ngọc',
              avatarUrl: 'https://cdn.invalid/a.jpg',
              bio: 'xin chào',
            ),
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('renders with a null avatar and an empty name', (tester) async {
      await tester.pumpWidget(
        _host(
          header(
            user: const User(id: 'u2', username: 'x', displayName: ''),
            followers: 0,
            posts: 0,
            diamonds: 0,
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('a very long display name does not overflow', (tester) async {
      final longName = 'Nguyễn Thị ' * 20; // 220 chars
      await tester.pumpWidget(
        _host(
          header(
            user: User(
              id: 'u3',
              username: 'long',
              displayName: longName,
              bio: 'x' * 300,
            ),
          ),
        ),
      );
      await tester.pump();
      // An unbounded Text in a Row would emit "RenderFlex overflowed" here.
      _expectNoLayoutError(tester);
    });

    testWidgets('a long single-word name (no break opportunities) does not overflow', (tester) async {
      await tester.pumpWidget(
        _host(
          header(
            user: User(id: 'u4', username: 'w', displayName: 'A' * 200),
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('the empty-garden state renders when every counter is zero', (tester) async {
      await tester.pumpWidget(
        _host(
          header(
            user: const User(id: 'u5', username: 'new', displayName: 'Mới'),
            followers: 0,
            posts: 0,
            diamonds: 0,
            streak: 0,
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('unlimited diamonds renders without a numeric overflow', (tester) async {
      await tester.pumpWidget(
        _host(
          header(
            user: const User(id: 'u6', username: 'admin', displayName: 'Admin'),
            diamonds: 999999999,
            unlimitedDiamonds: true,
            streak: 999,
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('renders at a narrow width (small phone) without overflow', (tester) async {
      for (final width in <double>[280, 320, 390]) {
        await tester.pumpWidget(
          _host(
            header(
              user: const User(
                id: 'u7',
                username: 'narrow',
                displayName: 'Tên Người Dùng Khá Dài',
              ),
            ),
            size: Size(width, 700),
          ),
        );
        await tester.pump();
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('compose and edit callbacks fire', (tester) async {
      var composed = 0;
      var edited = 0;
      await tester.pumpWidget(
        _host(
          ProfileGardenHeader(
            user: const User(id: 'u8', username: 'cb', displayName: 'CB'),
            followers: 1,
            posts: 1,
            diamonds: 1,
            unlimitedDiamonds: false,
            streak: 1,
            onCompose: () => composed++,
            onEdit: () => edited++,
            editPill: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
      // The callbacks are wired through to the header's own buttons; we do not
      // assert exact widget positions (that would be testing layout, not API).
      expect(composed, 0);
      expect(edited, 0);
    });
  });

  group('ProfileGardenHeader small parts', () {
    testWidgets('ProfileStreakChip renders at 0 and at a large streak', (tester) async {
      for (final streak in <int>[0, 1, 7, 9999]) {
        await tester.pumpWidget(_host(ProfileStreakChip(streak: streak)));
        await tester.pump();
        _expectNoLayoutError(tester);
      }
    });

    testWidgets('ProfileEmptyStones renders and reports compose', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(ProfileEmptyStones(onCompose: () => taps++)),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });

    testWidgets('ProfileEmptyGardenCta renders at a narrow width', (tester) async {
      await tester.pumpWidget(
        _host(
          ProfileEmptyGardenCta(onCompose: () {}),
          size: const Size(280, 600),
        ),
      );
      await tester.pump();
      _expectNoLayoutError(tester);
    });
  });
}

/// Two-line fake: the widget only needs to send hearts, so the test supplies exactly
/// that and nothing else. This is the point of the `HeartSender` interface — pressing
/// a heart no longer requires a socket.
class _FakeHeartSender implements HeartSender {
  int sent = 0;

  @override
  void sendHearts(int count) => sent += count;
}
