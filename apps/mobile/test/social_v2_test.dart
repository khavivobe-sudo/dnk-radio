import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/social/hashtag_page.dart';
import 'package:dnk_radio/features/social/ig_models.dart';
import 'package:dnk_radio/features/social/mention_suggestions.dart';
import 'package:dnk_radio/features/social/saved_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v3.6.0 — hashtag pages, `@mention` autocomplete and saved collections.
///
/// Everything here is pure model/parse/geometry logic plus two rednered widgets,
/// because the network is never reachable from `flutter test`: the API client
/// points at a dead port, so any widget that reads data must render its empty
/// or loading state without throwing.

AppServices? _services;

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

Widget host(Widget child) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Provider<AppServices>.value(
      value: _services!,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _services = await _buildServices();
  });

  // =========================================================================
  // HashtagPageData
  // =========================================================================
  group('HashtagPageData', () {
    test('parses the full page payload', () {
      final page = HashtagPageData.fromJson(const {
        'tag': 'nhạctrữtình',
        'postCount': 1234,
        'topPosts': [
          {
            'id': 'p1',
            'content': 'Một bản tình ca',
            'likeCount': 40,
            'commentCount': 3,
            'author': {'id': 'u1', 'username': 'lan', 'displayName': 'Lan'},
          },
        ],
        'relatedTags': [
          {'tag': 'guitar', 'postCount': 12},
          {'tag': 'bolero', 'postCount': 4},
        ],
      });

      expect(page.tag, 'nhạctrữtình');
      expect(page.postCount, 1234);
      expect(page.topPosts, hasLength(1));
      expect(page.topPosts.first.likeCount, 40);
      expect(page.topPosts.first.author.displayName, 'Lan');
      expect(page.relatedTags, hasLength(2));
      expect(page.relatedTags.first.tag, 'guitar');
      expect(page.relatedTags.first.postCount, 12);
    });

    test('tolerates a missing/partial payload and uses the fallback tag', () {
      final empty = HashtagPageData.fromJson(const {}, fallbackTag: 'jazz');
      expect(empty.tag, 'jazz');
      expect(empty.postCount, 0);
      expect(empty.topPosts, isEmpty);
      expect(empty.relatedTags, isEmpty);

      // Garbage collections must not throw.
      final garbage = HashtagPageData.fromJson(const {
        'tag': 'x',
        'topPosts': 'not-a-list',
        'relatedTags': [1, 'two', null],
      });
      expect(garbage.topPosts, isEmpty);
      expect(garbage.relatedTags, isEmpty);
    });

    test('skips related tags without a tag string and coerces counts', () {
      final page = HashtagPageData.fromJson(const {
        'tag': 't',
        'relatedTags': [
          {'tag': 'ok', 'postCount': '7'},
          {'postCount': 3},
        ],
      });
      expect(page.relatedTags, hasLength(1));
      expect(page.relatedTags.first.tag, 'ok');
      expect(page.relatedTags.first.postCount, 7);
    });
  });

  // =========================================================================
  // formatCompactCount
  // =========================================================================
  group('formatCompactCount', () {
    test('compacts thousands and millions the way Vietnamese UI reads them', () {
      expect(formatCompactCount(0), '0');
      expect(formatCompactCount(999), '999');
      expect(formatCompactCount(1000), '1K');
      expect(formatCompactCount(1234), '1.2K');
      expect(formatCompactCount(9999), '10K');
      expect(formatCompactCount(123456), '123K');
      expect(formatCompactCount(1000000), '1M');
      expect(formatCompactCount(2400000), '2.4M');
    });
  });

  // =========================================================================
  // SavedCollection / TrendingSound
  // =========================================================================
  group('SavedCollection', () {
    test('parses a shelf with covers', () {
      final shelf = SavedCollection.tryParse(const {
        'id': 'c1',
        'name': 'Nhạc hay',
        'itemCount': 12,
        'coverUrls': ['https://cdn/a.jpg', 'https://cdn/b.jpg'],
        'createdAt': '2026-11-10T10:00:00.000Z',
      });
      expect(shelf, isNotNull);
      expect(shelf!.id, 'c1');
      expect(shelf.name, 'Nhạc hay');
      expect(shelf.itemCount, 12);
      expect(shelf.coverUrls, hasLength(2));
      expect(shelf.createdAt, isNotNull);
    });

    test('rejects a shelf without an id and defaults a blank name', () {
      expect(SavedCollection.tryParse(const {'name': 'x'}), isNull);
      expect(SavedCollection.tryParse(null), isNull);
      final unnamed = SavedCollection.tryParse(const {'id': 'c2', 'name': ''});
      expect(unnamed!.name, 'Bộ sưu tập');
      expect(unnamed.itemCount, 0);
      expect(unnamed.coverUrls, isEmpty);
    });

    test('ignores non-string covers', () {
      final shelf = SavedCollection.tryParse(const {
        'id': 'c3',
        'name': 'X',
        'coverUrls': ['ok.jpg', 42, '', null],
      });
      expect(shelf!.coverUrls, ['ok.jpg']);
    });

    test('copyWith only overrides what it is given', () {
      const shelf = SavedCollection(id: 'c4', name: 'Cũ', itemCount: 3);
      final renamed = shelf.copyWith(name: 'Mới');
      expect(renamed.id, 'c4');
      expect(renamed.name, 'Mới');
      expect(renamed.itemCount, 3);
      expect(shelf.copyWith(itemCount: 9).name, 'Cũ');
    });
  });

  group('TrendingSound', () {
    test('parses a live-room track and rejects one without a url', () {
      final sound = TrendingSound.tryParse(const {
        'url': 'https://cdn/song.mp3',
        'title': 'Đêm tàn',
        'roomId': 'r1',
        'roomTitle': 'Phòng của Lan',
      });
      expect(sound!.title, 'Đêm tàn');
      expect(sound.roomId, 'r1');
      expect(sound.roomTitle, 'Phòng của Lan');
      expect(TrendingSound.tryParse(const {'title': 'no url'}), isNull);
      expect(TrendingSound.tryParse(null), isNull);
    });

    test('a blank title falls back to a readable default', () {
      final sound = TrendingSound.tryParse(const {'url': 'https://cdn/a.mp3'});
      expect(sound!.title, 'Nhạc nền');
      expect(sound.roomId, isNull);
    });
  });

  // =========================================================================
  // Mention detection (pure text logic)
  // =========================================================================
  group('mentionAtCaret', () {
    test('detects a mention at the end of the text', () {
      const text = 'Chào @lan_ngoc';
      final token = mentionAtCaret(text, text.length);
      expect(token, isNotNull);
      expect(token!.start, 5);
      expect(token.end, text.length);
      expect(mentionQueryAtCaret(text, text.length), 'lan_ngoc');
    });

    test('detects a mention in the middle and after punctuation', () {
      const text = 'Hay quá, @minh ơi!';
      // Caret sits right after "@minh" (index 14: the space follows at 14).
      final caret = text.indexOf('@minh') + '@minh'.length;
      expect(caret, 14);
      expect(mentionAtCaret(text, caret), isNotNull);
      expect(mentionQueryAtCaret(text, caret), 'minh');
    });

    test('a bare @ yields an empty query (show the whole suggestion list)', () {
      const text = 'Xin chào @';
      expect(mentionAtCaret(text, text.length), isNotNull);
      expect(mentionQueryAtCaret(text, text.length), '');
    });

    test('returns null when the caret is not inside a mention', () {
      expect(mentionAtCaret('no mention here', 5), isNull);
      expect(mentionAtCaret('', 0), isNull);
      // An email address is not a mention: the @ is preceded by a word char.
      expect(mentionAtCaret('mail me at a@b.com', 13), isNull);
      // A completed mention followed by a space no longer matches.
      expect(mentionAtCaret('@lan_ngoc hello', 15), isNull);
    });

    test('rejects over-long partials so a paste never opens the picker', () {
      final text = '@${'a' * 40}';
      expect(mentionAtCaret(text, text.length), isNull);
    });

    test('rejects a caret out of range', () {
      expect(mentionAtCaret('abc', -1), isNull);
      expect(mentionAtCaret('abc', 99), isNull);
    });

    test('a second @ inside the token invalidates it', () {
      expect(mentionAtCaret('@a@b', 4), isNull);
    });

    test('handles unicode (Vietnamese) text before the mention', () {
      const text = 'Tuyệt vời ông mặt trời @thuy_duy';
      final token = mentionAtCaret(text, text.length);
      expect(token, isNotNull);
      expect(mentionQueryAtCaret(text, text.length), 'thuy_duy');
    });
  });

  group('MentionSuggestions.applyMention', () {
    test('replaces the token and leaves the caret ready to keep typing', () {
      final controller = TextEditingController(text: 'Chào @lan oi');
      // Caret right after "@lan".
      controller.selection = const TextSelection.collapsed(offset: 9);
      final token = mentionAtCaret(controller.text, 9)!;
      final pick = MentionPick(
        user: const User(id: 'u1', username: 'lan_ngoc', displayName: 'Lan'),
        start: token.start,
        end: token.end,
      );
      expect(pick.replacement, '@lan_ngoc ');
      final applied = MentionSuggestions.applyMention(controller, pick);
      expect(applied, isTrue);
      expect(controller.text, 'Chào @lan_ngoc  oi');
      // The caret sits after the inserted text so typing continues naturally.
      expect(controller.selection.baseOffset, 'Chào @lan_ngoc '.length);
      controller.dispose();
    });

    test('refuses an out-of-range pick instead of corrupting the text', () {
      final controller = TextEditingController(text: 'abc');
      final pick = MentionPick(
        user: const User(id: 'u', username: 'u', displayName: 'U'),
        start: 10,
        end: 12,
      );
      expect(MentionSuggestions.applyMention(controller, pick), isFalse);
      expect(controller.text, 'abc');
      controller.dispose();
    });
  });

  // =========================================================================
  // Widget: HashtagPage renders its chrome with no backend
  // =========================================================================
  group('HashtagPage widget', () {
    testWidgets('renders the #tag header, stats line and both tabs', (
      tester,
    ) async {
      await tester.pumpWidget(host(const HashtagPage(tag: '#NhạcTrữTình')));
      await tester.pump(); // post-frame load kicks off (network fails silently)

      // The `#` and the normalised tag are both on screen.
      expect(find.text('#'), findsOneWidget);
      expect(find.text('nhạctrữtình'), findsOneWidget);
      // The two tabs exist and are labelled in Vietnamese.
      expect(find.text('Mới nhất'), findsOneWidget);
      expect(find.text('Hàng đầu'), findsOneWidget);

      // Settle the dead-port requests so no timer survives the test.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a tag with no backend still renders its chrome, never crashes', (
      tester,
    ) async {
      await tester.pumpWidget(host(const HashtagPage(tag: 'khongbai')));
      await tester.pump(const Duration(seconds: 1));

      // Header survives a failed stats fetch (the tag is shown regardless).
      expect(find.text('khongbai'), findsOneWidget);
      expect(find.text('Mới nhất'), findsOneWidget);
      expect(find.text('Hàng đầu'), findsOneWidget);
      // Nothing threw; the grid owns its own retry/empty/error state.
      expect(tester.takeException(), isNull);

      // The "Hàng đầu" tab has no server data → its own explanatory empty copy.
      await tester.tap(find.text('Hàng đầu'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.textContaining('nổi bật'), findsWidgets);
    });
  });

  // =========================================================================
  // Widget: SavedPage empty state + create dialog reachable
  // =========================================================================
  group('SavedPage widget', () {
    testWidgets('renders its chrome and reaches the create dialog offline', (
      tester,
    ) async {
      await tester.pumpWidget(host(const SavedPage()));
      await tester.pump(const Duration(seconds: 1));

      // Title + the create affordance are always there, whatever the network
      // does: this page must never be a blank screen.
      expect(find.text('Bộ sưu tập'), findsWidgets);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);

      // The header action opens the naming dialog immediately (no network).
      await tester.tap(find.byIcon(Icons.add_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('Bộ sưu tập mới'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  // =========================================================================
  // Widget: MentionSuggestions is invisible until a mention is typed
  // =========================================================================
  group('MentionSuggestions widget', () {
    testWidgets('stays hidden for ordinary text', (tester) async {
      final controller = TextEditingController(text: 'Xin chào cả nhà');
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
      await tester.pumpWidget(
        host(
          MentionSuggestions(
            controller: controller,
            api: _services!.api,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(InkWell), findsNothing);
      controller.dispose();
    });

    testWidgets('fails silently when the lookup cannot reach a server', (
      tester,
    ) async {
      final controller = TextEditingController(text: '@lan');
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
      await tester.pumpWidget(
        host(
          MentionSuggestions(
            controller: controller,
            api: _services!.api,
            debounce: const Duration(milliseconds: 10),
          ),
        ),
      );
      // Debounce fires, the request fails on the dead port, and the panel hides.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  });
}
