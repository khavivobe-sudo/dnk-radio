// Chat / Telegram-grade tests (v3.5.0 R1, task-5).
//
// Pure model + widget logic for the new surface: stickers, reply-preview
// parsing, preview copy and rendered sticker art. No network, no mocks of the
// server — everything here runs offline and deterministically.
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_stickers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DmSticker', () {
    test('parses a catalog entry and keeps defaults for sparse payloads', () {
      final full = DmSticker.tryParse(const {
        'id': 'vui_ve',
        'name': 'Vui vẻ',
        'emoji': '😄',
        'pack': 'cam_xuc',
        'size': 160,
      });
      expect(full, isNotNull);
      expect(full!.id, 'vui_ve');
      expect(full.name, 'Vui vẻ');
      expect(full.emoji, '😄');
      expect(full.pack, 'cam_xuc');
      expect(full.size, 160);

      final sparse = DmSticker.tryParse(const {'id': 'meo_con'});
      expect(sparse, isNotNull);
      expect(sparse!.name, 'meo_con', reason: 'name falls back to the id');
      expect(sparse.emoji, '🙂');
      expect(sparse.size, 160);
    });

    test('rejects entries without an id and skips them in a list', () {
      expect(DmSticker.tryParse(const {'name': 'no id'}), isNull);
      expect(DmSticker.tryParse(null), isNull);
      final list = DmSticker.listFrom(const [
        {'id': 'a', 'emoji': '😄'},
        {'name': 'broken'},
        {'id': 'b', 'emoji': '🔥'},
      ]);
      expect(list.map((s) => s.id).toList(), ['a', 'b']);
    });

    test('packs parse, skip empty ones and expose Vietnamese labels', () {
      final packs = DmStickerPack.listFrom(const [
        {
          'pack': 'cam_xuc',
          'items': [
            {'id': 'vui_ve', 'emoji': '😄'},
          ],
        },
        {
          'pack': 'dang_yeu',
          'items': [
            {'id': 'meo_con', 'emoji': '🐱'},
          ],
        },
        {'pack': 'empty', 'items': <Object>[]},
      ]);
      expect(packs.length, 2, reason: 'an empty pack is dropped');
      expect(packs[0].label, 'Cảm xúc');
      expect(packs[1].label, 'Đáng yêu');
    });

    test('an unknown pack falls back to its raw code as the label', () {
      const pack = DmStickerPack(pack: 'mystery', items: []);
      expect(pack.label, 'mystery');
    });
  });

  group('sticker messages', () {
    DmMessage stickerMessage({
      String? stickerId = 'vui_ve',
      String? stickerEmoji = '😄',
      String text = '😄',
      DateTime? deletedAt,
    }) {
      return DmMessage(
        id: 'm-1',
        conversationId: 'c-1',
        senderId: 'u-1',
        type: 'sticker',
        text: text,
        stickerId: stickerId,
        stickerEmoji: stickerEmoji,
        deletedAt: deletedAt,
      );
    }

    test('isSticker / isText are mutually exclusive', () {
      final sticker = stickerMessage();
      expect(sticker.isSticker, isTrue);
      expect(sticker.isText, isFalse);
      expect(sticker.isImage, isFalse);
      expect(sticker.isVoice, isFalse);
    });

    test('parses stickerId and the resolved emoji from a server DTO', () {
      final parsed = DmMessage.tryParse(const {
        'id': 'm-9',
        'conversationId': 'c-1',
        'senderId': 'u-1',
        'type': 'sticker',
        'text': '😄',
        'stickerId': 'vui_ve',
        'sticker': {'id': 'vui_ve', 'name': 'Vui vẻ', 'emoji': '😄'},
      });
      expect(parsed, isNotNull);
      expect(parsed!.isSticker, isTrue);
      expect(parsed.stickerId, 'vui_ve');
      expect(parsed.stickerEmoji, '😄');
    });

    test('a recalled sticker leaks neither the id nor the emoji', () {
      final parsed = DmMessage.tryParse(const {
        'id': 'm-10',
        'conversationId': 'c-1',
        'senderId': 'u-1',
        'type': 'sticker',
        'stickerId': 'vui_ve',
        'sticker': {'id': 'vui_ve', 'emoji': '😄'},
        'deletedAt': '2026-11-14T10:00:00.000Z',
      });
      expect(parsed, isNotNull);
      expect(parsed!.isDeleted, isTrue);
      expect(parsed.stickerId, isNull);
      expect(parsed.stickerEmoji, isNull);
    });

    test('dmPreview describes a sticker instead of showing an empty body', () {
      expect(dmPreview(stickerMessage()), 'Nhãn dán 😄');
      expect(
        dmPreview(stickerMessage(stickerEmoji: null, text: '')),
        'Nhãn dán',
      );
      // A recalled sticker keeps the recall copy.
      expect(
        dmPreview(stickerMessage(deletedAt: DateTime(2026, 11, 14))),
        'Tin nhắn đã thu hồi',
      );
    });

    test('copyWith patches sticker fields without touching the rest', () {
      final original = stickerMessage();
      final patched = original.copyWith(stickerId: 'meo_con', stickerEmoji: '🐱');
      expect(patched.stickerId, 'meo_con');
      expect(patched.stickerEmoji, '🐱');
      expect(patched.id, original.id);
      expect(patched.type, 'sticker');
      // Untouched means untouched.
      final same = original.copyWith(text: 'x');
      expect(same.stickerId, 'vui_ve');
      expect(same.stickerEmoji, '😄');
    });
  });

  group('reply previews of stickers', () {
    test('a quoted sticker carries type + stickerId for the quote strip', () {
      final preview = DmReplyPreview.tryParse(const {
        'id': 'm-1',
        'senderId': 'u-1',
        'senderName': 'Lan',
        'type': 'sticker',
        'text': '',
        'deleted': false,
        'stickerId': 'meo_con',
      });
      expect(preview, isNotNull);
      expect(preview!.isSticker, isTrue);
      expect(preview.isText, isFalse);
      expect(preview.stickerId, 'meo_con');
      expect(preview.previewText, 'Nhãn dán');
    });

    test('fromMessage copies the sticker id for optimistic replies', () {
      const message = DmMessage(
        id: 'm-2',
        conversationId: 'c-1',
        senderId: 'u-1',
        type: 'sticker',
        stickerId: 'tim_rong',
      );
      final preview = DmReplyPreview.fromMessage(message);
      expect(preview.type, 'sticker');
      expect(preview.stickerId, 'tim_rong');
      expect(preview.previewText, 'Nhãn dán');
    });

    test('a non-sticker preview is unaffected by the new field', () {
      final preview = DmReplyPreview.tryParse(const {
        'id': 'm-3',
        'type': 'text',
        'text': 'xin chào',
      });
      expect(preview!.stickerId, isNull);
      expect(preview.isSticker, isFalse);
      expect(preview.previewText, 'xin chào');
    });
  });

  group('DmStickerArt', () {
    testWidgets('paints without throwing for every sticker family', (
      tester,
    ) async {
      // One id per family: face / cute / badge.
      for (final id in ['vui_ve', 'meo_con', 'ngoi_sao']) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: DmStickerArt(stickerId: id, emoji: '😄', size: 96),
            ),
          ),
        );
        expect(find.byType(DmStickerArt), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders the emoji fallback and survives reduce-motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Center(
              child: DmStickerArt(stickerId: 'vui_ve', emoji: '😄', size: 96),
            ),
          ),
        ),
      );
      expect(find.text('😄'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unknown sticker id still renders (placeholder art)', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: DmStickerArt(stickerId: 'khong_ton_tai', size: 64),
          ),
        ),
      );
      expect(find.byType(DmStickerArt), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('respects the requested size', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(child: DmStickerArt(stickerId: 'vui_ve', size: 150)),
        ),
      );
      final box = tester.getSize(find.byType(DmStickerArt));
      expect(box.width, 150);
      expect(box.height, 150);
    });
  });
}
