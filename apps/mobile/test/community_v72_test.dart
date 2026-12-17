import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_widgets.dart';
import 'package:dnk_radio/features/profile/profile_page.dart';
import 'package:dnk_radio/features/social/comments_sheet.dart';
import 'package:dnk_radio/features/social/community_tab_page.dart';
import 'package:dnk_radio/features/social/ig_grid.dart';
import 'package:dnk_radio/features/social/ig_post_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient({required super.store}) : super(baseUrl: 'http://127.0.0.1:1');

  int reactCalls = 0;
  int unreactCalls = 0;
  int saveCalls = 0;
  int unsaveCalls = 0;
  int taggedCalls = 0;
  int savedPostsCalls = 0;
  List<String> createdComments = [];

  final List<Post> feedPosts = [
    Post(
      id: 'p-1',
      author: const User(
        id: 'u-dj',
        username: 'dj_minh',
        displayName: 'DJ Minh',
      ),
      content: 'Đêm radio cực chill cùng #RadioChill và @linh_ng',
      likeCount: 5,
      commentCount: 2,
      likedByMe: false,
      savedByMe: false,
      createdAt: DateTime(2026, 12, 4, 9, 0),
    ),
  ];

  @override
  Future<Paged<Post>> feed({
    String? cursor,
    int limit = 20,
    String filter = 'all',
  }) async {
    return Paged<Post>(items: feedPosts, nextCursor: null);
  }

  @override
  Future<UserProfileView> userProfile(String id) async {
    return UserProfileView(
      user: const User(
        id: 'u-me',
        username: 'linh_ng',
        displayName: 'Linh Nguyễn',
        bio: 'Yêu radio đêm',
        followerCount: 12,
        followingCount: 7,
        postsCount: 1,
      ),
      isFollowing: false,
      followerCount: 12,
      followingCount: 7,
      postsCount: 1,
    );
  }

  @override
  Future<Paged<Post>> userPosts(
    String id, {
    String? cursor,
    int limit = 24,
  }) async {
    return Paged<Post>(items: feedPosts, nextCursor: null);
  }

  @override
  Future<Json> reactToPost(String postId, String type) async {
    reactCalls++;
    return <String, dynamic>{
      'counts': <String, dynamic>{type: 6},
      'mine': type,
      'total': 6,
    };
  }

  @override
  Future<Json> unreactToPost(String postId) async {
    unreactCalls++;
    return <String, dynamic>{
      'counts': <String, dynamic>{},
      'mine': null,
      'total': 5,
    };
  }

  @override
  Future<Json> raw(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    if (path == '/api/v1/stories/feed') {
      return const <String, dynamic>{'items': <dynamic>[]};
    }
    if (path == '/api/v1/explore') {
      return const <String, dynamic>{'items': <dynamic>[], 'nextCursor': null};
    }
    if (path == '/api/v1/social/communities') {
      return const <String, dynamic>{'items': <dynamic>[], 'nextCursor': null};
    }
    if (path.endsWith('/save')) {
      if (method == 'POST') saveCalls++;
      if (method == 'DELETE') unsaveCalls++;
      return const <String, dynamic>{'saved': true};
    }
    if (path.contains('/social/tags/')) {
      taggedCalls++;
      return const <String, dynamic>{'items': <dynamic>[], 'nextCursor': null};
    }
    if (path == '/api/v1/me/saved') {
      savedPostsCalls++;
      return const <String, dynamic>{'items': <dynamic>[], 'nextCursor': null};
    }
    if (path.endsWith('/comments') && method == 'GET') {
      return <String, dynamic>{
        'items': [
          {
            'id': 'c-1',
            'postId': 'p-1',
            'author': {
              'id': 'u-fan',
              'username': 'an_tran',
              'displayName': 'An Trần',
            },
            'content': 'Bài hay quá!',
            'likeCount': 3,
            'likedByMe': false,
            'replies': <dynamic>[],
          },
        ],
        'nextCursor': null,
      };
    }
    if (path.endsWith('/comments') && method == 'POST') {
      final content = '${body?['content'] ?? ''}';
      createdComments.add(content);
      return <String, dynamic>{
        'comment': {
          'id': 'c-new-${createdComments.length}',
          'postId': 'p-1',
          'author': {
            'id': 'u-me',
            'username': 'linh_ng',
            'displayName': 'Linh Nguyễn',
          },
          'content': content,
          'parentId': body?['parentId'],
          'likeCount': 0,
          'likedByMe': false,
          'replies': <dynamic>[],
        },
      };
    }
    return const <String, dynamic>{'items': <dynamic>[]};
  }
}

class _StubAuthState extends AuthState {
  _StubAuthState({
    required super.api,
    required super.socket,
    required super.store,
    required super.settings,
    this.stubUser,
  });

  final User? stubUser;

  @override
  User? get user => stubUser;
}

Future<({AppServices services, _StubAuthState auth, _FakeApiClient api})>
_makeEnv({User? user}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = _FakeApiClient(store: store);
  final settings = AppSettings(store);
  await settings.load();
  final services = AppServices(
    api: api,
    socket: SocketClient(clock: api.clock),
    store: store,
    settings: settings,
    miniPlayer: MiniPlayerState(),
    flags: FeatureFlags(),
    connectivity: ConnectivityState(),
  );
  final auth = _StubAuthState(
    api: api,
    socket: services.socket,
    store: store,
    settings: settings,
    stubUser:
        user ??
        const User(
          id: 'u-me',
          username: 'linh_ng',
          displayName: 'Linh Nguyễn',
        ),
  );
  return (services: services, auth: auth, api: api);
}

Widget _wrap(AppServices services, AuthState auth, Widget child) {
  return MultiProvider(
    providers: [
      Provider<AppServices>.value(value: services),
      ChangeNotifierProvider<AuthState>.value(value: auth),
      ChangeNotifierProvider<MiniPlayerState>.value(
        value: services.miniPlayer,
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      home: child,
    ),
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    LivePresence.instance.reset();
  });

  testWidgets('IgPostCard double-tap pops heart, likes, and bookmark saves', (
    tester,
  ) async {
    final env = await _makeEnv();
    Post latest = env.api.feedPosts.first;

    await tester.pumpWidget(
      _wrap(
        env.services,
        env.auth,
        Scaffold(
          body: SingleChildScrollView(
            child: IgPostCard(
              post: latest,
              onChanged: (p) => latest = p,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('DJ Minh'), findsOneWidget);
    expect(find.text('5 lượt thích'), findsOneWidget);
    expect(find.text('Xem tất cả 2 bình luận'), findsOneWidget);

    // Double-tap editorial body triggers heart animation and unified react('like')
    final target = find.textContaining('Đêm radio cực chill');
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byKey(const ValueKey<String>('ig-double-tap-heart')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    expect(env.api.reactCalls, 1);
    expect(latest.likedByMe, isTrue);
    expect(latest.likeCount, 6);
    expect(find.text('6 lượt thích'), findsOneWidget);

    // Bookmark button saves optimistically
    await tester.tap(find.byIcon(Icons.bookmark_border_rounded));
    await tester.pump();
    expect(env.api.saveCalls, 1);
    expect(latest.savedByMe, isTrue);
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
  });

  testWidgets('CommentsSheet lists comments, prefills @mention on reply, and sends', (
    tester,
  ) async {
    final env = await _makeEnv();

    await tester.pumpWidget(
      _wrap(
        env.services,
        env.auth,
        Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showCommentsSheet(
                context,
                postId: 'p-1',
                initialCommentCount: 1,
              ),
              child: const Text('Mở bình luận'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở bình luận'));
    await tester.pumpAndSettle();

    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(find.text('Bài hay quá!'), findsOneWidget);

    // Tapping "Trả lời" prefills @an_tran in the composer
    await tester.tap(find.text('Trả lời'));
    await tester.pump();
    expect(find.text('Đang trả lời @an_tran'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@an_tran cảm ơn bạn nhiều!');
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();

    expect(env.api.createdComments, ['@an_tran cảm ơn bạn nhiều!']);
    expect(find.text('@an_tran cảm ơn bạn nhiều!'), findsOneWidget);
  });

  testWidgets('CommunityTabPage shows 4 Instagram segments and exactly 1 vertical Scrollable', (
    tester,
  ) async {
    final env = await _makeEnv();

    await tester.pumpWidget(
      _wrap(
        env.services,
        env.auth,
        const Scaffold(body: SizedBox(height: 900, child: CommunityTabPage())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Bảng tin'), findsOneWidget);
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(find.text('Khám phá'), findsOneWidget);
    expect(find.text('Nhóm'), findsOneWidget);

    int countVerticalScrollables() {
      return find
          .byType(Scrollable)
          .evaluate()
          .where((e) {
            final s = e.widget as Scrollable;
            return s.axisDirection == AxisDirection.down ||
                s.axisDirection == AxisDirection.up;
          })
          .length;
    }

    // Default segment (Bảng tin) renders IgPostCard with exactly 1 vertical Scrollable
    expect(countVerticalScrollables(), 1);
    expect(find.byType(IgPostCard), findsOneWidget);

    // Đang theo dõi renders vertical IgPostCard feed with exactly 1 vertical Scrollable
    await tester.tap(find.text('Đang theo dõi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(countVerticalScrollables(), 1);
    expect(find.byType(IgPostCard), findsOneWidget);

    // Khám phá renders search bar + IgPostGrid with exactly 1 vertical Scrollable
    await tester.tap(find.text('Khám phá'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(countVerticalScrollables(), 1);
    expect(find.textContaining('Tìm kiếm'), findsOneWidget);
  });

  testWidgets('ProfilePage renders Instagram TabBar with Tác phẩm, Được gắn thẻ, Đã lưu', (
    tester,
  ) async {
    final env = await _makeEnv();

    await tester.pumpWidget(
      _wrap(env.services, env.auth, const ProfilePage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byType(TabBar),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 100));

    final tabBarFinder = find.byType(TabBar);
    expect(tabBarFinder, findsOneWidget);
    expect(
      find.descendant(of: tabBarFinder, matching: find.text('Tác phẩm')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tabBarFinder, matching: find.text('Được gắn thẻ')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tabBarFinder, matching: find.text('Đã lưu')),
      findsOneWidget,
    );

    // Switch to Được gắn thẻ -> calls taggedPosts
    await tester.tap(
      find.descendant(of: tabBarFinder, matching: find.text('Được gắn thẻ')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.api.taggedCalls, greaterThanOrEqualTo(1));
    expect(find.text('Chưa có bài viết được gắn thẻ'), findsOneWidget);

    // Switch to Đã lưu -> calls savedPosts
    await tester.tap(
      find.descendant(of: tabBarFinder, matching: find.text('Đã lưu')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.api.savedPostsCalls, greaterThanOrEqualTo(1));
    expect(find.text('Bộ sưu tập'), findsOneWidget);
  });

  testWidgets('IgPostGrid skips locked posts so no blank tiles render', (
    tester,
  ) async {
    final env = await _makeEnv();
    final posts = [
      const Post(
        id: 'p-locked',
        author: User(id: 'u-1', username: 'secret', displayName: 'Secret'),
        content: '',
        isLocked: true,
      ),
      const Post(
        id: 'p-open',
        author: User(id: 'u-2', username: 'public', displayName: 'Public Author'),
        content: 'Bài công khai',
        isLocked: false,
      ),
    ];

    await tester.pumpWidget(
      _wrap(
        env.services,
        env.auth,
        Scaffold(
          body: IgPostGrid(
            fetch: (_) async => (items: posts, nextCursor: null),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Public Author'), findsOneWidget);
    expect(find.text('Secret'), findsNothing);
  });

  testWidgets('DmMessage parses sharedPost and DmTextBubble renders preview card', (
    tester,
  ) async {
    final env = await _makeEnv();
    final parsed = DmMessage.tryParse({
      'id': 'm-share-1',
      'conversationId': 'c-1',
      'senderId': 'u-me',
      'type': 'text',
      'text': 'https://dnkradio.app/p/p-1',
      'sharedPost': {
        'id': 'p-1',
        'text': 'Khoảnh khắc đêm radio rất đáng nhớ',
        'author': {
          'id': 'u-dj',
          'username': 'dj_minh',
          'displayName': 'DJ Minh',
        },
      },
    });
    expect(parsed, isNotNull);
    expect(parsed!.sharedPost, isNotNull);
    expect(parsed.sharedPost!.id, 'p-1');
    expect(dmPreview(parsed), 'Đã chia sẻ một bài viết');

    await tester.pumpWidget(
      _wrap(
        env.services,
        env.auth,
        Scaffold(
          body: Center(
            child: DmTextBubble(message: parsed, mine: true),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('DJ Minh'), findsOneWidget);
    expect(find.text('Khoảnh khắc đêm radio rất đáng nhớ'), findsOneWidget);
  });
}
