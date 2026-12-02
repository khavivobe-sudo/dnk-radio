import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/social/locked_post_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v5.1.0 — followers-only posts on the client.
///
/// The privacy guarantee itself lives on the server (a locked payload arrives
/// with `content: ''` and `imageUrls: []`), so what is asserted here is the
/// client half of the contract:
///
///  * an old backend's payload — no `visibility`, no `isLocked` — still
///    parses to a normal, readable post;
///  * a locked post is recognised, and the card that renders it shows the
///    follow call-to-action **without** rendering the caption it may still be
///    holding in memory;
///  * `copyWith` keeps `visibility`/`isLocked`, because the optimistic like
///    path rebuilds a post from a `copyWith` and would otherwise silently
///    unlock a card.
AppServices? _services;
AuthState? _auth;

User _author({String id = 'u-author'}) =>
    User(id: id, username: 'tac_gia', displayName: 'Tác giả');

Post _lockedPost({String content = '', String authorId = 'u-author'}) => Post(
  id: 'p-locked',
  author: _author(id: authorId),
  content: content,
  visibility: 'followers',
  isLocked: true,
);

Future<void> _buildServices() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = ApiClient(baseUrl: 'http://127.0.0.1:1', store: store);
  _services = AppServices(
    api: api,
    socket: SocketClient(clock: api.clock),
    store: store,
    settings: AppSettings(store),
    miniPlayer: MiniPlayerState(),
    flags: FeatureFlags(),
    connectivity: ConnectivityState(),
  );
  _auth = AuthState(
    api: api,
    socket: _services!.socket,
    store: store,
    settings: _services!.settings,
  );
}

Widget _host(Widget child, {Size size = const Size(390, 844)}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Provider<AppServices>.value(
      value: _services!,
      child: ChangeNotifierProvider<AuthState>.value(
        value: _auth!,
        child: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: true),
          child: Scaffold(
            backgroundColor: const Color(0xFF08060A),
            body: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _buildServices();
  });

  group('Post visibility parsing', () {
    test('a legacy payload without visibility/isLocked is a normal post', () {
      final post = Post.fromJson(const {
        'id': 'p1',
        'author': {'id': 'u1', 'username': 'lan', 'displayName': 'Lan'},
        'content': 'Xin chào',
        'imageUrls': ['https://cdn/x.jpg'],
        'likeCount': 3,
      });

      expect(post.visibility, 'public');
      expect(post.isLocked, isFalse);
      expect(post.isFollowersOnly, isFalse);
      expect(post.content, 'Xin chào');
      expect(post.imageUrls, hasLength(1));
    });

    test('a locked payload parses with the body already withheld', () {
      final post = Post.fromJson(const {
        'id': 'p2',
        'author': {'id': 'u2', 'username': 'an', 'displayName': 'An'},
        'content': '',
        'imageUrls': <String>[],
        'visibility': 'followers',
        'isLocked': true,
      });

      expect(post.visibility, 'followers');
      expect(post.isFollowersOnly, isTrue);
      expect(post.isLocked, isTrue);
      expect(post.content, isEmpty);
      expect(post.imageUrls, isEmpty);
      // The author summary is what makes the card renderable at all.
      expect(post.author.displayName, 'An');
    });

    test('a followers-only post the viewer may read is not locked', () {
      final post = Post.fromJson(const {
        'id': 'p3',
        'author': {'id': 'u3', 'username': 'binh', 'displayName': 'Bình'},
        'content': 'Chỉ bạn bè đọc được',
        'visibility': 'followers',
        'isLocked': false,
      });

      expect(post.isFollowersOnly, isTrue);
      expect(post.isLocked, isFalse);
      expect(post.content, 'Chỉ bạn bè đọc được');
    });

    test('copyWith keeps visibility and isLocked', () {
      // The optimistic like rebuilds the post from `copyWith(likedByMe:)`, so a
      // dropped lock flag would flip a locked card into a readable one.
      final liked = _lockedPost().copyWith(likedByMe: true, likeCount: 1);
      expect(liked.likedByMe, isTrue);
      expect(liked.likeCount, 1);
      expect(liked.visibility, 'followers');
      expect(liked.isLocked, isTrue);

      final unlocked = liked.copyWith(isLocked: false, visibility: 'public');
      expect(unlocked.isLocked, isFalse);
      expect(unlocked.visibility, 'public');
    });
  });

  group('community grid paging contract', () {
    test('reads items and a cursor', () {
      final page = Paged<Post>.fromJson(const {
        'items': [
          {
            'id': 'g1',
            'author': {'id': 'u1', 'username': 'lan', 'displayName': 'Lan'},
            'imageUrls': ['https://cdn/a.jpg'],
          },
        ],
        'nextCursor': 'abc',
      }, Post.fromJson);

      expect(page.items, hasLength(1));
      expect(page.nextCursor, 'abc');
      expect(page.hasMore, isTrue);
    });

    test('the last page has no cursor and reports no more', () {
      final page = Paged<Post>.fromJson(const {
        'items': <Object>[],
        'nextCursor': null,
      }, Post.fromJson);

      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
    });

    test('a malformed items field degrades to an empty page, not a throw', () {
      final page = Paged<Post>.fromJson(const {'items': 'nope'}, Post.fromJson);
      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
    });
  });

  group('LockedPostCard', () {
    testWidgets('shows the follow call-to-action and never the caption', (
      tester,
    ) async {
      // Even if a caller hands over a post that still carries text, the card
      // must not paint it: the server withholds it, and the client should not
      // be a second place where a caption could slip through.
      await tester.pumpWidget(
        _host(LockedPostCard(post: _lockedPost(content: 'BÍ MẬT KHÔNG LỘ'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('BÍ MẬT KHÔNG LỘ'), findsNothing);
      expect(find.text('Theo dõi để xem bài viết này'), findsOneWidget);
      expect(find.text('Chỉ người theo dõi'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Theo dõi'), findsOneWidget);
      // The author stays reachable — a locked post is a door, not a wall.
      expect(find.text('Tác giả'), findsOneWidget);
    });

    testWidgets('the author sees a hint instead of a follow button', (
      tester,
    ) async {
      // The server never locks a post for its own author, so this is a guard
      // against a stale page showing "Follow yourself".
      await _auth!.applyUser(
        const User(id: 'u-author', username: 'me', displayName: 'Tôi'),
      );

      await tester.pumpWidget(
        _host(LockedPostCard(post: _lockedPost(authorId: 'u-author'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bài viết của bạn'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Theo dõi'), findsNothing);
    });

    testWidgets('pumps cleanly with animations enabled', (tester) async {
      // `disableAnimations: false` takes the blurred branch; it must still pump
      // cleanly (a BackdropFilter inside an unbounded box is a classic crash).
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Provider<AppServices>.value(
            value: _services!,
            child: ChangeNotifierProvider<AuthState>.value(
              value: _auth!,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: LockedPostCard(post: _lockedPost()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
