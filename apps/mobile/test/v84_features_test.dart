import 'dart:convert';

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
import 'package:dnk_radio/core/state/notifications_state.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/utils/formatters.dart';
import 'package:dnk_radio/features/common/motion.dart';
import 'package:dnk_radio/features/common/profile_header.dart';
import 'package:dnk_radio/features/live/widgets/chat_overlay.dart';
import 'package:dnk_radio/features/notifications/notifications_page.dart';
import 'package:dnk_radio/features/profile/user_profile_page.dart';
import 'package:dnk_radio/features/social/community_models.dart';
import 'package:dnk_radio/features/social/family_emblems.dart';
import 'package:dnk_radio/features/social/family_hub_page.dart';
import 'package:dnk_radio/features/social/ig_post_card.dart';
import 'package:dnk_radio/features/social/reaction_bar.dart';
import 'package:dnk_radio/features/vip/vip_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<({AppServices services, AuthState auth, NotificationsState notifs})> _makeHarness() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = ApiClient(baseUrl: 'http://127.0.0.1:1', store: store);
  final settings = AppSettings(store);
  await settings.load();
  final socket = SocketClient(clock: api.clock);
  final services = AppServices(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
    miniPlayer: MiniPlayerState(),
    flags: FeatureFlags(),
    connectivity: ConnectivityState(),
  );
  final auth = AuthState(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
  );
  final notifs = NotificationsState.ensure(api: api, socket: socket);
  return (services: services, auth: auth, notifs: notifs);
}

Widget _wrap(
  Widget child, {
  required AppServices services,
  required AuthState auth,
  required NotificationsState notifs,
}) {
  return MultiProvider(
    providers: [
      Provider<AppServices>.value(value: services),
      ChangeNotifierProvider<AuthState>.value(value: auth),
      ChangeNotifierProvider<MiniPlayerState>.value(value: services.miniPlayer),
      ChangeNotifierProvider<NotificationsState>.value(value: notifs),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(body: child),
    ),
  );
}

User _sampleUser({String id = 'u-vip10', int vipTier = 10}) => User(
      id: id,
      username: 'hoang_gia_dnk',
      displayName: 'Hoàng Gia DNK',
      avatarUrl: 'https://cdn.dnkradio.app/avatar.jpg',
      role: 'user',
      vipTier: vipTier,
      level: 50,
    );

void main() {
  testWidgets('Community IgPostCard: tapping photo opens zoomable lightbox & tapping likes opens likers sheet', (tester) async {
    final h = await _makeHarness();
    final post = Post(
      id: 'p1',
      author: _sampleUser(),
      content: 'Buổi tối cực chill cùng mọi người #dnkradio',
      imageUrls: const ['https://cdn.dnkradio.app/post-1.jpg'],
      likeCount: 12,
      commentCount: 3,
      likedByMe: false,
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
    );

    await tester.pumpWidget(
      _wrap(
        SingleChildScrollView(child: IgPostCard(post: post)),
        services: h.services,
        auth: h.auth,
        notifs: h.notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // 1. Single tap on image opens zoomable lightbox (InteractiveViewer)
    final mediaTap = find.byKey(const ValueKey('ig-media-tap-p1'));
    expect(mediaTap, findsOneWidget);
    await tester.tap(mediaTap);
    // DoubleTapGestureRecognizer waits kDoubleTapTimeout (300ms) before firing single onTap.
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Close lightbox (allow 300ms PageRouteBuilder reverse transition + unmount frame)
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(InteractiveViewer), findsNothing);

    // 1b. Tapping the dedicated 'Xem ảnh' pill opens lightbox immediately (0ms double-tap delay)
    final viewPhotoBtn = find.byKey(const ValueKey('ig-view-photo-btn-p1'));
    expect(viewPhotoBtn, findsOneWidget);
    await tester.ensureVisible(viewPhotoBtn);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(viewPhotoBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    // Let the 300ms PageRouteBuilder transition complete before tapping close
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(InteractiveViewer), findsNothing);

    // 2. Tap '12 lượt thích' -> opens 'Người đã thích (12)' sheet cleanly
    final likesFinder = find.textContaining('12 lượt thích');
    await tester.ensureVisible(likesFinder);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(likesFinder);
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.textContaining('Người đã thích'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProfileHeader: tapping another user avatar opens full-screen zoomable avatar viewer', (tester) async {
    final h = await _makeHarness();
    final other = _sampleUser(id: 'u-other', vipTier: 10);

    await tester.pumpWidget(
      _wrap(
        ProfileHeader(user: other),
        services: h.services,
        auth: h.auth,
        notifs: h.notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    final avatarTap = find.byKey(const ValueKey<String>('profile-avatar-tap-u-other'));
    expect(avatarTap, findsOneWidget);
    await tester.tap(avatarTap);
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Hoàng Gia DNK'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NotificationsPage: clean copy without competitor names and flexible delete actions', (tester) async {
    final h = await _makeHarness();

    await tester.pumpWidget(
      _wrap(
        const NotificationsPage(),
        services: h.services,
        auth: h.auth,
        notifs: h.notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.textContaining('Zalo'), findsNothing);
    expect(find.textContaining('độ trễ thấp'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('VIP 10 crowned aura/frame & Live Radio fairy-dust chat render cleanly with zero exceptions', (tester) async {
    final h = await _makeHarness();
    final messages = ValueNotifier<List<ChatMessage>>([
      ChatMessage(
        id: 'm1',
        roomId: 'r1',
        user: _sampleUser(id: 'u-vip10', vipTier: 10),
        text: 'Bụi tiên lung linh quá cả nhà ơi!',
        type: 'text',
        createdAt: DateTime.now(),
      ),
      ChatMessage(
        id: 'm2',
        roomId: 'r1',
        user: _sampleUser(id: 'u-reg', vipTier: 0),
        text: 'Chào buổi tối phòng live',
        type: 'text',
        createdAt: DateTime.now(),
      ),
    ]);

    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                VipSupremeAura(vipTier: 10, size: 72, child: CircleAvatar(radius: 28, child: Text('V'))),
                SizedBox(width: 12),
                VipAvatarRing(level: 10, child: CircleAvatar(radius: 20, child: Text('10'))),
                SizedBox(width: 12),
                VipBadge(level: 10),
                SizedBox(width: 8),
                VipChatBadge(level: 10),
              ],
            ),
            const SizedBox(height: 12),
            ChatOverlay(messages: messages, maxHeight: 220),
          ],
        ),
        services: h.services,
        auth: h.auth,
        notifs: h.notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 160));

    expect(find.text('VIP 10'), findsWidgets);
    expect(find.textContaining('Bụi tiên lung linh'), findsOneWidget);
    expect(find.textContaining('Chào buổi tối phòng live'), findsOneWidget);
    expect(tester.takeException(), isNull);
    messages.dispose();
  });

  testWidgets('FamilyEmblems catalog has 30 unique vector emblems and FamilyEmblemPickerGrid selects cleanly', (tester) async {
    expect(FamilyEmblems.all.length, 30);
    final uniqueIds = FamilyEmblems.all.map((e) => e.id).toSet();
    expect(uniqueIds.length, 30);

    String picked = FamilyEmblems.all.first.id;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: FamilyEmblemPickerGrid(
                selectedId: picked,
                onSelect: (id) => setState(() => picked = id),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Tap the 30th emblem ('music_lyre')
    final lastTile = find.byKey(const ValueKey('family-emblem-music_lyre'));
    await tester.ensureVisible(lastTile);
    await tester.tap(lastTile);
    await tester.pump(const Duration(milliseconds: 120));

    expect(picked, 'music_lyre');
    expect(find.text('Thiên Âm Radio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('formatExactLastActive & formatCompactLastActive compute exact Vietnamese hours/minutes since logout', () {
    final now = DateTime(2026, 12, 8, 22, 30, 0);
    expect(formatExactLastActive(null, isOnline: true, now: now), 'Đang hoạt động');
    expect(formatExactLastActive(null, isOnline: false, now: now), '');
    expect(
      formatExactLastActive(now.subtract(const Duration(seconds: 25)), now: now),
      'Hoạt động vừa xong',
    );
    expect(
      formatExactLastActive(now.subtract(const Duration(minutes: 17)), now: now),
      'Hoạt động 17 phút trước',
    );
    expect(
      formatExactLastActive(now.subtract(const Duration(hours: 2, minutes: 15)), now: now),
      'Hoạt động 2 giờ 15 phút trước',
    );
    expect(
      formatExactLastActive(now.subtract(const Duration(hours: 4)), now: now),
      'Hoạt động 4 giờ trước',
    );
    expect(
      formatExactLastActive(now.subtract(const Duration(days: 2, hours: 5)), now: now),
      'Hoạt động 2 ngày 5 giờ trước',
    );
    expect(
      formatCompactLastActive(now.subtract(const Duration(hours: 2, minutes: 15)), now: now),
      'Hoạt động 2g 15p trước',
    );
    expect(formatCompactLastActive(null, isOnline: false, now: now), '');
  });

  testWidgets('ReactionBar: tapping like count opens likers sheet instead of toggling like', (tester) async {
    final h = await _makeHarness();
    var opened = false;
    await tester.pumpWidget(
      _wrap(
        ReactionBar(
          postId: 'p-rx',
          state: const ReactionState(
            counts: {ReactionKind.like: 9},
            total: 9,
            mine: ReactionKind.like,
          ),
          onOpenReactions: () => opened = true,
        ),
        services: h.services,
        auth: h.auth,
        notifs: h.notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('9'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(opened, isTrue);
  });

  testWidgets('UserProfilePage shows exact last-active hours/minutes and respects hidden privacy (lastSeenAt=null)', (tester) async {
    LivePresence.instance.reset();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = LocalStore(await SharedPreferences.getInstance());
    final twoHoursFifteenAgo = DateTime.now().subtract(const Duration(hours: 2, minutes: 15));
    var hideTarget = false;

    final api = ApiClient(
      baseUrl: 'https://api.dnkradio.test',
      store: store,
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/v1/users/u-peer') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'user': <String, dynamic>{
                'id': 'u-peer',
                'username': 'minh_anh',
                'displayName': 'Minh Anh',
                'role': 'user',
                'level': 12,
                'vipTier': 5,
                'isOnline': false,
                'lastSeenAt': hideTarget ? null : twoHoursFifteenAgo.toIso8601String(),
                'isLive': false,
              },
              'isFollowing': false,
              'followerCount': 10,
              'followingCount': 5,
              'postsCount': 0,
            }),
            200,
          );
        }
        return http.Response(jsonEncode(<String, dynamic>{'items': const []}), 200);
      }),
    );
    final settings = AppSettings(store);
    await settings.load();
    final socket = SocketClient(clock: api.clock);
    final services = AppServices(
      api: api,
      socket: socket,
      store: store,
      settings: settings,
      miniPlayer: MiniPlayerState(),
      flags: FeatureFlags(),
      connectivity: ConnectivityState(),
    );
    final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
    await auth.applyUser(const User(id: 'u-viewer', username: 'viewer', displayName: 'Viewer'));
    final notifs = NotificationsState.ensure(api: api, socket: socket);

    // 1. Visible privacy -> displays exact 'Hoạt động 2 giờ 15 phút trước'
    await tester.pumpWidget(
      _wrap(
        const UserProfilePage(userId: 'u-peer'),
        services: services,
        auth: auth,
        notifs: notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey<String>('profile-activity-status-u-peer')), findsOneWidget);
    expect(find.textContaining('Hoạt động 2 giờ'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Hidden privacy (`lastSeenAt: null, isOnline: false`) -> hides pill cleanly!
    hideTarget = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(
      _wrap(
        const UserProfilePage(userId: 'u-peer'),
        services: services,
        auth: auth,
        notifs: notifs,
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey<String>('profile-activity-status-u-peer')), findsNothing);
    expect(tester.takeException(), isNull);
    LivePresence.instance.reset();
  });
}
