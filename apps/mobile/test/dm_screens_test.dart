// DM screens: pump the inbox and the full chat page with a fake API at 360dp
// and 412dp, assert no overflow, and tap through the main controls.
import 'dart:async';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/chat/conversations_page.dart';
import 'package:dnk_radio/features/chat/dm_chat_page.dart';
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _me = 'me';
const _peer = {
  'id': 'u2',
  'username': 'minh',
  'displayName': 'Minh Anh',
};

String _ago(int minutes) =>
    DateTime.now().subtract(Duration(minutes: minutes)).toIso8601String();

Map<String, dynamic> _m(
  String id,
  String sender,
  String text, {
  int ago = 5,
  String type = 'text',
  Map<String, dynamic>? extra,
}) => {
  'id': id,
  'conversationId': 'c1',
  'senderId': sender,
  'type': type,
  'text': text,
  'createdAt': _ago(ago),
  ...?extra,
};

class FakeApi extends ApiClient {
  FakeApi(LocalStore store)
    : super(baseUrl: 'http://127.0.0.1:1', store: store);

  final List<Map<String, dynamic>> sent = [];
  final List<String> calls = [];
  Completer<void>? sendGate;
  int _n = 0;

  List<Map<String, dynamic>> messages = [
    _m('m1', 'u2', 'Chào bạn', ago: 30),
    _m('m2', 'u2', 'Hôm nay có lên phòng Live không?', ago: 29),
    _m('m3', _me, 'Có chứ ' * 30, ago: 20),
    _m('m4', _me, 'Mình lên lúc 8h', ago: 19),
    _m('m5', 'u2', '', ago: 10, type: 'voice', extra: {'durationMs': 7000}),
  ];

  @override
  Future<Map<String, dynamic>> raw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    calls.add('$method $path');
    if (method == 'GET' && path == '/api/v1/conversations') {
      return {
        'items': [
          {
            'id': 'c1',
            'otherUser': _peer,
            'unreadCount': 3,
            'lastActivityAt': _ago(2),
            'lastMessage': _m('m5', 'u2', '', type: 'voice'),
          },
          {
            'id': 'c2',
            'kind': 'group',
            'title': 'Team DJ',
            'memberCount': 5,
            'lastActivityAt': _ago(90),
            'lastMessage': _m('g1', 'u2', 'Họp tối nay nhé', ago: 90),
          },
        ],
      };
    }
    if (method == 'GET' && path.endsWith('/messages')) {
      return {'items': messages.reversed.toList()};
    }
    if (method == 'POST' && path.endsWith('/messages')) {
      sent.add(body ?? {});
      await sendGate?.future;
      return {
        'message': _m(
          'srv${_n++}',
          _me,
          '${body?['text'] ?? ''}',
          ago: 0,
          extra: {
            if (body?['replyToId'] != null) 'replyToId': body!['replyToId'],
          },
        ),
      };
    }
    if (method == 'DELETE' || path.contains('unsend')) {
      return {
        'message': _m(
          'm4',
          _me,
          '',
          extra: {'deletedAt': _ago(0)},
        ),
      };
    }
    if (method == 'GET' && path.endsWith('/pins')) return {'items': []};
    return <String, dynamic>{};
  }
}

late FakeApi api;
late AppServices services;
late AuthState auth;

Future<void> _setup() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  api = FakeApi(store);
  final settings = AppSettings(store);
  await settings.load();
  services = AppServices(
    api: api,
    socket: SocketClient(clock: api.clock),
    store: store,
    settings: settings,
    miniPlayer: MiniPlayerState(),
    flags: FeatureFlags(),
    connectivity: ConnectivityState(),
  );
  auth = AuthState(
    api: api,
    socket: services.socket,
    store: store,
    settings: settings,
  );
}

DmConversation get _conv => DmConversation.parse({
  'id': 'c1',
  'otherUser': _peer,
}, myId: _me);

Widget _app(Widget home, {Size size = const Size(360, 780)}) => MaterialApp(
  theme: AppTheme.dark(),
  navigatorKey: AppNav.navigatorKey,
  scaffoldMessengerKey: AppNav.messengerKey,
  // Providers above the Navigator so pushed routes (chat page) see them too.
  builder: (context, child) => MediaQuery(
    data: MediaQueryData(size: size),
    child: MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<AuthState>.value(value: auth),
        ChangeNotifierProvider<MiniPlayerState>.value(
          value: services.miniPlayer,
        ),
      ],
      child: child!,
    ),
  ),
  home: home,
);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

void _size(WidgetTester t, Size s) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    LivePresence.instance.reset();
  });
  setUp(_setup);

  for (final s in const [Size(360, 780), Size(412, 840)]) {
    testWidgets('inbox renders at ${s.width}dp without overflow', (t) async {
      _size(t, s);
      await t.pumpWidget(_app(const ConversationsPage(), size: s));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('Minh Anh'), findsOneWidget);
      expect(find.text('Team DJ'), findsOneWidget);
    });

    testWidgets('chat page renders at ${s.width}dp without overflow', (
      t,
    ) async {
      _size(t, s);
      await t.pumpWidget(
        _app(DmChatPage(conversation: _conv, myId: _me), size: s),
      );
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('Chào bạn'), findsOneWidget);
    });
  }

  testWidgets('inbox: tapping a row opens the chat, back returns', (t) async {
    _size(t, const Size(360, 780));
    await t.pumpWidget(_app(const ConversationsPage()));
    await _settle(t);
    await t.tap(find.text('Minh Anh'));
    await _settle(t);
    expect(find.byType(DmChatPage), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pageBack();
    await _settle(t);
    expect(find.byType(DmChatPage), findsNothing);
  });

  testWidgets('chat: send is optimistic, then reconciles', (t) async {
    _size(t, const Size(360, 780));
    api.sendGate = Completer<void>();
    await t.pumpWidget(_app(DmChatPage(conversation: _conv, myId: _me)));
    await _settle(t);

    // Mic is shown while the field is empty.
    expect(find.byKey(const ValueKey('dm-mic-button')), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Xin chào thế giới');
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('dm-send-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('dm-mic-button')), findsNothing);

    await t.tap(find.byKey(const ValueKey('dm-send-button')));
    await t.pump(); // one frame: local echo must already be on screen
    expect(find.text('Xin chào thế giới'), findsOneWidget);
    expect(api.sent.single['text'], 'Xin chào thế giới');

    api.sendGate!.complete();
    await _settle(t);
    expect(find.text('Xin chào thế giới'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('chat: mic tap shows the hold-to-record hint', (t) async {
    _size(t, const Size(360, 780));
    await t.pumpWidget(_app(DmChatPage(conversation: _conv, myId: _me)));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('dm-mic-button')));
    await t.pump();
    expect(find.textContaining('Giữ nút micro'), findsOneWidget);
  });

  testWidgets('chat: long-press -> reply shows the quote strip', (t) async {
    _size(t, const Size(360, 780));
    await t.pumpWidget(_app(DmChatPage(conversation: _conv, myId: _me)));
    await _settle(t);
    await t.longPress(find.text('Chào bạn'));
    await _settle(t);
    await t.tap(find.text('Trả lời'));
    await _settle(t);
    expect(find.byTooltip('Huỷ trả lời'), findsOneWidget);
    await t.tap(find.byTooltip('Huỷ trả lời'));
    await t.pump();
    expect(find.byTooltip('Huỷ trả lời'), findsNothing);
  });

  testWidgets('chat: long-press -> unsend recalls my message', (t) async {
    _size(t, const Size(360, 780));
    await t.pumpWidget(_app(DmChatPage(conversation: _conv, myId: _me)));
    await _settle(t);
    await t.longPress(find.text('Mình lên lúc 8h'));
    await _settle(t);
    await t.tap(find.text('Thu hồi').first);
    await _settle(t);
    // Confirm dialog.
    await t.tap(find.text('Thu hồi').last);
    await _settle(t);
    expect(t.takeException(), isNull);
    expect(
      api.calls.any((c) => c.contains('m4')),
      isTrue,
      reason: 'an unsend request for m4 must reach the API',
    );
  });
}
