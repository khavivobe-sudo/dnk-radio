import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/social/community_models.dart';
import 'package:dnk_radio/features/social/reaction_bar.dart';
import 'package:dnk_radio/features/social/suggested_user_card.dart';
import 'package:dnk_radio/features/social/trending_hashtag_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Widgets in `features/social` read `context.api` for URL absolutisation, so
/// the test host provides a real [AppServices] whose [ApiClient] never performs
/// a request (these tests only render, they never touch the network).
Widget host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Provider<AppServices>.value(
      value: _services(),
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(
          body: Center(child: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
}

/// Built once (in `setUpAll`, where `SharedPreferences` mock values are already
/// installed) and reused for every widget test.
AppServices? _cached;

AppServices _services() => _cached!;

Future<AppServices> _buildServices() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = ApiClient(baseUrl: 'http://127.0.0.1:1', store: store);
  return AppServices(
    api: api,
    socket: SocketClient(clock: api.clock),
    store: store,
    settings: AppSettings(store),
    miniPlayer: MiniPlayerState(),
      // Feature flags resolve synchronously from their compile-time
      // defaults when no store is supplied, so no async setup is needed here.
      flags: FeatureFlags(),
      // Starts online with no probe: these tests do not exercise networking.
      connectivity: ConnectivityState(),
    );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _cached = await _buildServices();
  });

  // =========================================================================
  // ReactionKind
  // =========================================================================
  group('ReactionKind', () {
    test('exposes exactly the six API values, in picker order', () {
      expect(ReactionKind.values.map((k) => k.wire).toList(), [
        'like',
        'love',
        'haha',
        'wow',
        'sad',
        'angry',
      ]);
    });

    test('every kind has a glyph, a Vietnamese label and an accent colour', () {
      for (final kind in ReactionKind.values) {
        expect(kind.glyph, isNotEmpty, reason: '${kind.wire} needs an emoji');
        expect(kind.label, isNotEmpty, reason: '${kind.wire} needs a label');
        expect(kind.colorValue, isNot(0), reason: '${kind.wire} needs a colour');
      }
    });

    test('parse falls back to like for unknown/empty wire values', () {
      expect(ReactionKind.parse('love'), ReactionKind.love);
      expect(ReactionKind.parse('LOVE'), ReactionKind.love);
      expect(ReactionKind.parse('thumbsup'), ReactionKind.like);
      expect(ReactionKind.parse(null), ReactionKind.like);
      expect(ReactionKind.tryParse('angry'), ReactionKind.angry);
      expect(ReactionKind.tryParse('nope'), isNull);
      expect(ReactionKind.tryParse(null), isNull);
      expect(ReactionKind.tryParse(''), isNull);
    });
  });

  // =========================================================================
  // ReactionState
  // =========================================================================
  group('ReactionState', () {
    test('parses counts, mine and the avatar row', () {
      final state = ReactionState.fromJson(const {
        'counts': {'like': 5, 'love': 2, 'haha': 0},
        'mine': 'love',
        'total': 7,
        'avatars': [
          {
            'id': 'u1',
            'displayName': 'Lan Ngọc',
            'avatarUrl': 'https://cdn/x.jpg',
            'type': 'love',
          },
          {'id': 'u2', 'displayName': 'Minh', 'type': 'haha'},
        ],
      });

      expect(state.countOf(ReactionKind.like), 5);
      expect(state.countOf(ReactionKind.love), 2);
      expect(state.countOf(ReactionKind.angry), 0);
      expect(state.mine, ReactionKind.love);
      expect(state.total, 7);
      expect(state.hasAny, isTrue);
      expect(state.avatars, hasLength(2));
      expect(state.avatars.first.id, 'u1');
      expect(state.avatars.first.type, ReactionKind.love);
      expect(state.avatars[1].avatarUrl, isNull);
    });

    test('dominant picks the most frequent emoji', () {
      final state = ReactionState.fromJson(const {
        'counts': {'like': 1, 'haha': 4, 'love': 2},
        'total': 7,
      });
      expect(state.dominant, ReactionKind.haha);
    });

    test('empty payload is safe (no counts, no mine, total 0)', () {
      final state = ReactionState.fromJson(const {});
      expect(state.mine, isNull);
      expect(state.total, 0);
      expect(state.hasAny, isFalse);
      expect(state.dominant, isNull);
      expect(state.avatars, isEmpty);
      expect(state.countOf(ReactionKind.like), 0);
    });

    test('total is derived from the counts when the server omits it', () {
      final state = ReactionState.fromJson(const {
        'counts': {'like': 3, 'wow': 4},
      });
      expect(state.total, 7);
    });

    test('batched hydration keeps share + saved flags', () {
      final state = ReactionState.fromJson(const {
        'counts': {'like': 1},
        'total': 1,
        'shareCount': 12,
        'saved': true,
      });
      expect(state.shareCount, 12);
      expect(state.savedByMe, isTrue);
    });

    test('withReaction ADDS on a fresh reaction', () {
      const start = ReactionState.empty;
      final next = start.withReaction(ReactionKind.like);
      expect(next.mine, ReactionKind.like);
      expect(next.countOf(ReactionKind.like), 1);
      expect(next.total, 1);
    });

    test('withReaction MOVES the vote instead of stacking it (like → love)', () {
      final liked = ReactionState.empty.withReaction(ReactionKind.like);
      final loved = liked.withReaction(ReactionKind.love);
      expect(loved.mine, ReactionKind.love);
      expect(loved.countOf(ReactionKind.like), 0, reason: 'the old emoji must drop');
      expect(loved.countOf(ReactionKind.love), 1);
      expect(loved.total, 1, reason: 'switching must not double count');
    });

    test('withReaction on the SAME emoji is a no-op', () {
      final liked = ReactionState.empty.withReaction(ReactionKind.like);
      final again = liked.withReaction(ReactionKind.like);
      expect(again.countOf(ReactionKind.like), 1);
      expect(again.total, 1);
    });

    test('withoutReaction removes my vote and decrements the total', () {
      final loved = ReactionState.empty.withReaction(ReactionKind.love);
      final removed = loved.withoutReaction();
      expect(removed.mine, isNull);
      expect(removed.countOf(ReactionKind.love), 0);
      expect(removed.total, 0);
    });

    test('withoutReaction is a no-op when I never reacted', () {
      const start = ReactionState.empty;
      expect(start.withoutReaction().total, 0);
      expect(start.withoutReaction().mine, isNull);
    });

    test('counts never go negative under repeated removals', () {
      var state = ReactionState.empty.withReaction(ReactionKind.sad);
      state = state.withoutReaction();
      state = state.withoutReaction();
      expect(state.countOf(ReactionKind.sad), 0);
      expect(state.total, greaterThanOrEqualTo(0));
    });
  });

  // =========================================================================
  // TrendingHashtag
  // =========================================================================
  group('TrendingHashtag', () {
    test('parses tag, count and the signed delta', () {
      final tag = TrendingHashtag.tryParse(const {
        'tag': 'nhạctrữtình',
        'postCount': 24,
        'delta': 3,
        'direction': 'up',
      })!;
      expect(tag.tag, 'nhạctrữtình');
      expect(tag.postCount, 24);
      expect(tag.delta, 3);
      expect(tag.isRising, isTrue);
      expect(tag.isFalling, isFalse);
      expect(tag.display, '#NHẠCTRỮTÌNH');
    });

    test('derives the direction from the delta when the server omits it', () {
      final up = TrendingHashtag.tryParse(const {'tag': 'a', 'delta': 2})!;
      final down = TrendingHashtag.tryParse(const {'tag': 'b', 'delta': -4})!;
      final flat = TrendingHashtag.tryParse(const {'tag': 'c', 'delta': 0})!;
      expect(up.direction, 'up');
      expect(down.direction, 'down');
      expect(flat.direction, 'flat');
      expect(flat.isRising, isFalse);
      expect(flat.isFalling, isFalse);
    });

    test('a long tag only capitalises its first letter', () {
      final tag = TrendingHashtag.tryParse(const {
        'tag': 'nhactrutinhdemkhuyakhuya',
      })!;
      expect(tag.display, '#Nhactrutinhdemkhuyakhuya');
    });

    test('rejects an entry with no tag', () {
      expect(TrendingHashtag.tryParse(const {'postCount': 4}), isNull);
      expect(TrendingHashtag.tryParse(null), isNull);
      expect(TrendingHashtag.tryParse('nope'), isNull);
    });
  });

  // =========================================================================
  // ActivityItem / ActivityFeedPage
  // =========================================================================
  group('ActivityItem', () {
    test('parses a reaction event with its actor and target post', () {
      final item = ActivityItem.tryParse(const {
        'id': 'reaction:p1:u2:1700',
        'kind': 'reaction',
        'action': 'đã thả ❤️ lên bài viết của bạn',
        'excerpt': 'Một chút nhạc trữ tình',
        'postId': 'p1',
        'actor': {'id': 'u2', 'username': 'bob', 'displayName': 'Bob'},
        'createdAt': '2026-11-13T10:00:00.000Z',
        'read': false,
      })!;
      expect(item.kind, 'reaction');
      expect(item.actor?.displayName, 'Bob');
      expect(item.hasPost, isTrue);
      expect(item.postId, 'p1');
      expect(item.excerpt, 'Một chút nhạc trữ tình');
      expect(item.createdAt, isNotNull);
      expect(item.read, isFalse);
    });

    test('gift events use the gift emoji as their glyph', () {
      final item = ActivityItem.tryParse(const {
        'id': 'gift:1',
        'kind': 'gift',
        'giftName': 'Hoa sen',
        'giftEmoji': '🪷',
        'roomId': 'r1',
      })!;
      expect(item.glyph, '🪷');
      expect(item.hasRoom, isTrue);
      expect(item.hasPost, isFalse);
    });

    test('every kind has a non-empty glyph and a follow is "social"', () {
      for (final kind in ['follow', 'reaction', 'comment', 'reply', 'gift', 'mention', 'unknown']) {
        final item = ActivityItem.tryParse({'id': 'x-$kind', 'kind': kind})!;
        expect(item.glyph, isNotEmpty, reason: 'kind $kind needs a glyph');
      }
      expect(ActivityItem.tryParse(const {'id': 'f', 'kind': 'follow'})!.isSocial, isTrue);
    });

    test('rejects entries with no id', () {
      expect(ActivityItem.tryParse(const {'kind': 'follow'}), isNull);
    });

    test('ActivityFeedPage parses items + cursor and reports hasMore', () {
      final page = ActivityFeedPage.fromJson(const {
        'items': [
          {'id': 'a', 'kind': 'follow'},
          {'id': 'b', 'kind': 'comment'},
          {'kind': 'broken'},
        ],
        'nextCursor': 'abc',
      });
      expect(page.items, hasLength(2), reason: 'the id-less row must be dropped');
      expect(page.nextCursor, 'abc');
      expect(page.hasMore, isTrue);

      expect(ActivityFeedPage.fromJson(const {}).hasMore, isFalse);
      expect(ActivityFeedPage.fromJson(const {'nextCursor': ''}).hasMore, isFalse);
    });
  });

  // =========================================================================
  // DiscoverPayload
  // =========================================================================
  group('DiscoverPayload', () {
    test('parses every collection and the stats block', () {
      final payload = DiscoverPayload.fromJson(const {
        'trendingHashtags': [
          {'tag': 'nhaccodien', 'postCount': 12, 'delta': 2, 'direction': 'up'},
        ],
        'suggestedUsers': [
          {'id': 'u1', 'username': 'lan', 'displayName': 'Lan'},
        ],
        'activeRooms': [
          {'id': 'r1', 'title': 'Đêm đàn', 'listenerCount': 42, 'status': 'live'},
        ],
        'topPosts': [
          {'id': 'p1', 'content': 'hello', 'likeCount': 9},
        ],
        'stats': {'liveNow': 2, 'onlineNow': 18, 'postsToday': 7},
        'unreadNotifications': 3,
      });

      expect(payload.trendingHashtags, hasLength(1));
      expect(payload.trendingHashtags.first.tag, 'nhaccodien');
      expect(payload.suggestedUsers.single.username, 'lan');
      expect(payload.activeRooms.single.title, 'Đêm đàn');
      expect(payload.activeRooms.single.listenerCount, 42);
      expect(payload.topPosts.single.likeCount, 9);
      expect(payload.stats.liveNow, 2);
      expect(payload.stats.onlineNow, 18);
      expect(payload.stats.postsToday, 7);
      expect(payload.unreadNotifications, 3);
    });

    test('an empty/garbage payload degrades to zeroes, never throws', () {
      final payload = DiscoverPayload.fromJson(const {
        'trendingHashtags': 'not-a-list',
        'suggestedUsers': null,
      });
      expect(payload.trendingHashtags, isEmpty);
      expect(payload.suggestedUsers, isEmpty);
      expect(payload.activeRooms, isEmpty);
      expect(payload.topPosts, isEmpty);
      expect(payload.stats.liveNow, 0);
      expect(payload.stats.onlineNow, 0);
      expect(payload.stats.postsToday, 0);
    });
  });

  // =========================================================================
  // SuggestedUserCard
  // =========================================================================
  group('SuggestedUserCard', () {
    testWidgets('renders the name, handle and a follow button', (tester) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 148,
            child: SuggestedUserCard(user: _suggestedUser()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Lan Ngọc'), findsOneWidget);
      expect(find.text('@lan_ngoc'), findsOneWidget);
      expect(find.text('Theo dõi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the follower count when the bio is empty', (tester) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            width: 148,
            child: SuggestedUserCard(
              user: User(
                id: 'u2',
                username: 'minh',
                displayName: 'Minh',
                followerCount: 1250,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1.3K người theo dõi'), findsOneWidget);
    });

    testWidgets('renders without motion when animations are disabled', (tester) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 148,
            child: SuggestedUserCard(user: _suggestedUser()),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Theo dõi'), findsOneWidget);
    });
  });

  // =========================================================================
  // FollowPill
  // =========================================================================
  group('FollowPill', () {
    testWidgets('flips to "Đang theo dõi" when initialFollowing is set', (tester) async {
      await tester.pumpWidget(
        host(
          FollowPill(
            user: _suggestedUser(),
            compact: true,
            initialFollowing: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Đang theo dõi'), findsOneWidget);
      expect(find.text('Theo dõi'), findsNothing);
    });
  });

  // =========================================================================
  // TrendingHashtagChip
  // =========================================================================
  group('TrendingHashtagChip', () {
    testWidgets('renders the tag, the post count and a rising delta', (tester) async {
      await tester.pumpWidget(
        host(
          TrendingHashtagChip(
            hashtag: TrendingHashtag.tryParse(const {
              'tag': 'nhaccodien',
              'postCount': 24,
              'delta': 3,
              'direction': 'up',
            })!,
            rank: 1,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('#NHACCODIEN'), findsOneWidget);
      expect(find.text('24 bài'), findsOneWidget);
      expect(find.text('+3'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a falling tag shows a downward delta', (tester) async {
      await tester.pumpWidget(
        host(
          TrendingHashtagChip(
            hashtag: TrendingHashtag.tryParse(const {
              'tag': 'cu',
              'postCount': 4,
              'delta': -2,
              'direction': 'down',
            })!,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('-2'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    });

    testWidgets('a flat tag hides the delta entirely', (tester) async {
      await tester.pumpWidget(
        host(
          TrendingHashtagChip(
            hashtag: TrendingHashtag.tryParse(const {
              'tag': 'on_dinh',
              'postCount': 2,
              'delta': 0,
              'direction': 'flat',
            })!,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('2 bài'), findsOneWidget);
      expect(find.text('+0'), findsNothing);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('selected state switches to the gold treatment', (tester) async {
      await tester.pumpWidget(
        host(
          TrendingHashtagChip(
            hashtag: TrendingHashtag.tryParse(const {
              'tag': 'hot',
              'postCount': 3,
            })!,
            selected: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('#HOT'), findsOneWidget);
    });

    testWidgets('skeleton twin renders at the chip height', (tester) async {
      await tester.pumpWidget(host(const TrendingHashtagChipSkeleton()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // ReactionBar (rendering only: the network path lives in the backend suite)
  // =========================================================================
  group('ReactionBar', () {
    testWidgets('shows "Thích" and an outline heart with no reactions', (tester) async {
      await tester.pumpWidget(
        host(
          const ReactionBar(postId: 'p1', state: ReactionState.empty),
        ),
      );
      await tester.pump();
      expect(find.text('Thích'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the emoji + total when reactions exist', (tester) async {
      final state = ReactionState.fromJson(const {
        'counts': {'love': 7},
        'mine': 'love',
        'total': 7,
      });
      await tester.pumpWidget(
        host(ReactionBar(postId: 'p1', state: state)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('7'), findsOneWidget);
      expect(find.text('❤️'), findsWidgets);
    });

    testWidgets('night tone renders without touch targets exploding', (tester) async {
      await tester.pumpWidget(
        host(
          const ReactionBar(
            postId: 'p1',
            state: ReactionState.empty,
            tone: ReactionBarTone.night,
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // ReactionSummary
  // =========================================================================
  group('ReactionSummary', () {
    testWidgets('is invisible when nobody reacted', (tester) async {
      await tester.pumpWidget(
        host(const ReactionSummary(state: ReactionState.empty)),
      );
      await tester.pump();
      expect(find.byType(SizedBox), findsWidgets);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('shows the total once there are reactions', (tester) async {
      final state = ReactionState.fromJson(const {
        'counts': {'like': 12, 'haha': 3},
        'total': 15,
      });
      await tester.pumpWidget(host(ReactionSummary(state: state)));
      await tester.pump();
      expect(find.text('15'), findsOneWidget);
    });
  });

  // =========================================================================
  // Design-system compliance
  // =========================================================================
  group('design system', () {
    testWidgets('the chip paints with DnkColors surfaces (no hard-coded black)',
        (tester) async {
      await tester.pumpWidget(
        host(
          TrendingHashtagChip(
            hashtag: TrendingHashtag.tryParse(const {'tag': 'x', 'postCount': 1})!,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final containers = tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(containers, isNotEmpty);
      for (final container in containers) {
        final decoration = container.decoration;
        if (decoration is BoxDecoration && decoration.color != null) {
          expect(
            decoration.color,
            isNot(const Color(0xFF000000)),
            reason: 'the palette never uses flat black',
          );
        }
      }
    });

    test('the reaction accent colours all come from the brand palette', () {
      // Every reaction tint must be a real DNK accent, not an arbitrary value.
      const allowed = <int>{
        0xFFB9C7E6, // moon-adjacent
        0xFFFF5C8A, // DnkColors.heart
        0xFFF5A524, // DnkColors.warning
        0xFFF0CE8E, // DnkColors.goldBright
        0xFF9FB8CF, // DnkColors.moonDim
        0xFFFF5A5F, // DnkColors.danger
      };
      for (final kind in ReactionKind.values) {
        expect(
          allowed.contains(kind.colorValue),
          isTrue,
          reason: '${kind.wire} uses an off-palette colour',
        );
      }
      expect(DnkColors.heart.toARGB32(), 0xFFFF5C8A);
    });
  });
}

/// A minimal user fixture for the widget tests.
User _suggestedUser() => const User(
      id: 'u1',
      username: 'lan_ngoc',
      displayName: 'Lan Ngọc',
      bio: 'Mỗi tối một bản tình ca.',
      followerCount: 320,
      vipTier: 2,
    );
