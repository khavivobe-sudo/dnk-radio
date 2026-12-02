import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/theme/day_phase.dart';
import 'package:dnk_radio/core/widgets/common.dart' show ShimmerBox;
import 'package:dnk_radio/features/home/courtyard_presence.dart';
import 'package:dnk_radio/features/home/courtyard_ritual.dart';
import 'package:dnk_radio/features/home/courtyard_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The courtyard lobby — the Home tab's front door.
///
/// These guard the three properties that are easy to break and expensive to
/// notice on a phone:
///  * the scene hangs exactly the lanterns the layout says it can, and the
///    overflow is reported so the cluster sheet has something to show;
///  * every lantern is reachable by tap and announces itself to a screen
///    reader with the room title and the real listener count;
///  * reduce-motion still renders the whole yard (nothing disappears, nothing
///    animates), and the scene leaves no timer running when it is disposed.

Room _room(int i, {int listeners = 12}) => Room(
  id: 'room-$i',
  title: 'Đêm ca $i',
  dj: User(id: 'dj-$i', username: 'dj$i', displayName: 'DJ $i'),
  listenerCount: listeners,
);

Widget _host(
  Widget child, {
  Size size = const Size(390, 844),
  bool reduceMotion = false,
}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        disableAnimations: reduceMotion,
      ),
      child: Scaffold(backgroundColor: DnkColors.ink, body: child),
    ),
  );
}

/// Pins the render surface to the phone size the scene was laid out for.
///
/// The scene positions everything from the [CourtyardLayout] it is given, so a
/// 390×844 layout on the default 800×600 test canvas puts the moon gate and the
/// own-lantern ritual below the hit-testable area.
void _pinSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _scene(
  List<Room> rooms, {
  CourtyardPresence presence = const CourtyardPresence.empty(),
  bool loading = false,
  int remaining = 0,
  bool hasMore = false,
  void Function(Room room)? onRoomTap,
  VoidCallback? onGateTap,
  VoidCallback? onOwnLanternTap,
  VoidCallback? onClusterTap,
  CourtyardStreak streak = const CourtyardStreak.cold(),
  bool lighting = false,
  Size size = const Size(390, 844),
  EdgeInsets padding = const EdgeInsets.only(top: 24, bottom: 12),
}) {
  final layout = CourtyardLayout.of(size, padding, roomCount: rooms.length);
  return CourtyardScene(
    layout: layout,
    rooms: rooms.take(layout.maxVisible).toList(growable: false),
    ranks: const {},
    following: const [],
    avatarUrlFor: (raw) => raw ?? '',
    onFollowTap: (_) {},
    onOpenFollowing: () {},
    empty: rooms.isEmpty,
    loading: loading,
    streak: streak,
    lighting: lighting,
    remaining: remaining,
    hasMore: hasMore,
    tickerLines: const ['Một ai đó vừa mở phòng Đêm ca'],
    palette: DayPalette.midnight,
    presence: presence,
    onRoomTap: onRoomTap ?? (_) {},
    onOwnLanternTap: onOwnLanternTap ?? () {},
    onClusterTap: onClusterTap ?? () {},
    onGateTap: onGateTap ?? () {},
  );
}

/// Pins the surface to [size], builds the scene for that same size, and pumps.
Future<void> _pumpScene(
  WidgetTester tester,
  List<Room> rooms, {
  Size size = const Size(390, 844),
  bool reduceMotion = false,
  CourtyardPresence presence = const CourtyardPresence.empty(),
  bool loading = false,
  int remaining = 0,
  bool hasMore = false,
  void Function(Room room)? onRoomTap,
  VoidCallback? onGateTap,
  VoidCallback? onOwnLanternTap,
  VoidCallback? onClusterTap,
  CourtyardStreak streak = const CourtyardStreak.cold(),
}) async {
  _pinSurface(tester, size);
  await tester.pumpWidget(
    _host(
      _scene(
        rooms,
        presence: presence,
        loading: loading,
        remaining: remaining,
        hasMore: hasMore,
        onRoomTap: onRoomTap,
        onGateTap: onGateTap,
        onOwnLanternTap: onOwnLanternTap,
        onClusterTap: onClusterTap,
        streak: streak,
        size: size,
      ),
      size: size,
      reduceMotion: reduceMotion,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  // =========================================================================
  // Layout
  // =========================================================================
  group('CourtyardLayout', () {
    test('caps the hanging lanterns at seven on a tall phone', () {
      final layout = CourtyardLayout.of(
        const Size(390, 844),
        EdgeInsets.zero,
        roomCount: 20,
      );
      expect(layout.maxVisible, lessThanOrEqualTo(7));
      expect(layout.slots.length, layout.maxVisible);
    });

    test('a compact screen drops the far row so labels never collide', () {
      final tall = CourtyardLayout.of(
        const Size(390, 900),
        EdgeInsets.zero,
        roomCount: 7,
      );
      final compact = CourtyardLayout.of(
        const Size(390, 640),
        EdgeInsets.zero,
        roomCount: 7,
      );
      expect(compact.maxVisible, lessThan(tall.maxVisible));
      expect(compact.slots.every((s) => s.row <= 1), isTrue);
    });

    test('every geometry stays inside its own viewport', () {
      for (final size in const [Size(320, 568), Size(390, 844), Size(820, 900)]) {
        final layout = CourtyardLayout.of(
          size,
          const EdgeInsets.only(top: 24, bottom: 12),
          roomCount: 7,
        );
        expect(layout.floorY, lessThan(layout.contentBottom));
        expect(layout.wallTop, greaterThan(layout.appBarBottom));
        expect(layout.gateRect.left, greaterThanOrEqualTo(0));
        expect(layout.gateRect.right, lessThanOrEqualTo(size.width));
        expect(layout.gateRect.bottom, lessThanOrEqualTo(layout.floorY + 0.01));
        for (final slot in layout.slots) {
          expect(slot.center.dx, inInclusiveRange(0, size.width));
          expect(slot.center.dy, lessThan(layout.floorY));
        }
      }
    });

    test('zero rooms still yields the featured slot for the empty state', () {
      final layout = CourtyardLayout.of(
        const Size(390, 844),
        EdgeInsets.zero,
        roomCount: 0,
      );
      expect(layout.slots, isNotEmpty);
      expect(layout.maxVisible, 0);
    });
  });

  // =========================================================================
  // Scene
  // =========================================================================
  group('CourtyardScene', () {
    testWidgets('hangs a lantern per room and labels it with the real count', (
      tester,
    ) async {
      await _pumpScene(tester, [_room(1), _room(2)]);
      await tester.pump();

      expect(find.text('Đêm ca 1'), findsOneWidget);
      expect(find.text('Đêm ca 2'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Đêm ca 1.*12 người đang nghe')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tapping a lantern opens its room', (tester) async {
      Room? opened;
      await _pumpScene(
        tester,
        [_room(1)],
        onRoomTap: (room) => opened = room,
      );
      await tester.pump();

      await tester.tap(find.text('Đêm ca 1'));
      // The lantern plays its ignite flash for 230 ms before navigating.
      await tester.pump(const Duration(milliseconds: 300));
      expect(opened?.id, 'room-1');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the moon gate and my own lantern are both tappable', (
      tester,
    ) async {
      var gate = 0;
      var own = 0;
      await _pumpScene(
        tester,
        [_room(1)],
        onGateTap: () => gate++,
        onOwnLanternTap: () => own++,
      );
      await tester.pump();

      await tester.tap(find.text('Treo đèn lên sóng'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(gate, 1);

      await tester.tap(find.text('Đèn của tôi'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(own, 1);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a lit streak reads as “Đêm thứ N”', (tester) async {
      await _pumpScene(
        tester,
        [_room(1)],
        streak: const CourtyardStreak(streak: 4, litToday: true),
      );
      await tester.pump();
      expect(find.text('Đêm thứ 4'), findsOneWidget);
      expect(find.text('Đã thắp · yên tâm nghe nhạc'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the overflow cluster only appears when rooms did not fit', (
      tester,
    ) async {
      await _pumpScene(tester, [_room(1)]);
      await tester.pump();
      expect(find.textContaining('phòng nữa'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await _pumpScene(tester, [_room(1)], remaining: 4, hasMore: true);
      await tester.pump();
      expect(find.text('còn 4 phòng nữa'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the empty yard points at the gate instead of a blank wall', (
      tester,
    ) async {
      await _pumpScene(tester, const []);
      await tester.pump();
      expect(find.text('Thắp đèn mở phòng đầu tiên'), findsOneWidget);
      expect(find.text('Treo đèn lên sóng'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('loading paints lantern skeletons, not a bare spinner', (
      tester,
    ) async {
      // v5.1.0 — the first paint used to be a centred spinner over an empty
      // yard. A skeleton in the lantern slots says "rooms are arriving", so the
      // yard keeps its shape while loading.
      await _pumpScene(tester, const [], loading: true);
      await tester.pump();

      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // The skeleton is announced once, not once per shimmer block.
      expect(find.bySemanticsLabel('Đang tải phòng chờ'), findsOneWidget);
      // The empty-state call to action must not race the skeleton.
      expect(find.text('Thắp đèn mở phòng đầu tiên'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the presence line reaches the ticker', (tester) async {
      await _pumpScene(
        tester,
        [_room(1)],
        presence: const CourtyardPresence(
          totalOnline: 37,
          inRooms: 12,
          listeners: 11,
          djs: 1,
        ),
      );
      await tester.pump();
      expect(find.text('37 người trong sân'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reduce-motion renders the whole yard and settles', (
      tester,
    ) async {
      await _pumpScene(
        tester,
        [_room(1), _room(2)],
        reduceMotion: true,
      );
      await tester.pump();

      expect(find.text('Đêm ca 1'), findsOneWidget);
      expect(find.text('Đêm ca 2'), findsOneWidget);
      expect(find.text('Treo đèn lên sóng'), findsOneWidget);

      // Nothing schedules frames while reduced, so a long pump settles.
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a size change re-bakes without throwing', (tester) async {
      await _pumpScene(tester, [_room(1), _room(2)]);
      await tester.pump();

      await _pumpScene(tester, [_room(1), _room(2)], size: const Size(820, 900));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(find.text('Đêm ca 2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });

  // =========================================================================
  // Data contracts
  // =========================================================================
  group('CourtyardPresence', () {
    test('reads the flat and the nested shape the socket sends', () {
      final flat = CourtyardPresence.fromJson(const {
        'totalOnline': 9,
        'inRooms': 4,
        'listeners': 3,
        'djs': 1,
      });
      final nested = CourtyardPresence.fromJson(const {
        'presence': {'totalOnline': 9, 'inRooms': 4, 'listeners': 3, 'djs': 1},
      });
      expect(flat.totalOnline, 9);
      expect(nested.totalOnline, 9);
      expect(flat, isNot(isA<Type>()));
      expect(nested.inRooms, 4);
    });

    test('missing fields degrade to zero instead of throwing', () {
      final presence = CourtyardPresence.fromJson(const {});
      expect(presence.totalOnline, 0);
      expect(presence.isEmpty, isTrue);
    });

    test('activity lines without text are discarded', () {
      expect(CourtyardActivity.tryParse(null), isNull);
      expect(CourtyardActivity.tryParse(const {'type': 'gift'}), isNull);
      expect(CourtyardActivity.tryParse(const {'text': '   '}), isNull);
      final parsed = CourtyardActivity.tryParse(const {
        'text': 'Ai đó vừa tặng Hằng Nga',
        'type': 'gift',
        'roomId': 'r1',
        'at': '2026-01-01T10:00:00Z',
      });
      expect(parsed?.roomId, 'r1');
      expect(parsed?.at?.isUtc, isFalse);
    });
  });

  group('CourtyardRitual', () {
    test('lighting twice in one day keeps the streak, not doubles it', () async {
      final first = await CourtyardRitual.lightToday();
      expect(first.litToday, isTrue);
      expect(first.streak, 1);

      final second = await CourtyardRitual.lightToday();
      expect(second.streak, 1);

      final loaded = await CourtyardRitual.load();
      expect(loaded.litToday, isTrue);
      expect(loaded.streak, 1);
    });

    test('a cold store reads as unlit with a zero streak', () async {
      final cold = await CourtyardRitual.load();
      expect(cold.litToday, isFalse);
      expect(cold.streak, 0);
    });
  });
}
