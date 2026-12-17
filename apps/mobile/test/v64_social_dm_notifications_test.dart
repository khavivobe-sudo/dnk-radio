import 'package:dnk_radio/core/platform/app_links.dart';
import 'package:dnk_radio/core/services/realtime_notification_service.dart';
import 'package:dnk_radio/features/social/feed_super_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppLinks deep-link parsing (Live + DM + Zalo Quick Bar Inbox)', () {
    test('parses live room links across both schemes', () {
      expect(AppLinks.roomIdOf('dnkradio://live/room-123'), 'room-123');
      expect(AppLinks.roomIdOf('app://live/room-abc'), 'room-abc');
      expect(AppLinks.roomIdOf('dnkradio://dm/conv-1'), isNull);
    });

    test('parses DM notification deep links and inbox quick-bar link', () {
      expect(AppLinks.dmConversationIdOf('dnkradio://dm/conv-42'), 'conv-42');
      expect(AppLinks.dmConversationIdOf('app://dm/conv-99'), 'conv-99');
      expect(AppLinks.dmConversationIdOf('dnkradio://live/room-1'), isNull);

      expect(AppLinks.isInboxLink('dnkradio://inbox'), isTrue);
      expect(AppLinks.isInboxLink('app://inbox'), isTrue);
      expect(AppLinks.isInboxLink('dnkradio://live/room-1'), isFalse);
    });
  });

  group('PostVoiceNote — Community Radio Voice Clips', () {
    test('encodes and parses inline voice clips while preserving clean caption text', () {
      final encoded = PostVoiceNote.encode(
        text: 'Đêm nay trời mưa nhẹ #TamSuDem',
        voiceUrl: 'https://cdn.dnkradio.app/voice/abc.m4a',
        durationMs: 22000,
      );
      expect(PostVoiceNote.hasVoice(encoded), isTrue);

      final parsed = PostVoiceNote.parse(encoded);
      expect(parsed, isNotNull);
      expect(parsed!.url, 'https://cdn.dnkradio.app/voice/abc.m4a');
      expect(parsed.durationMs, 22000);
      expect(parsed.cleanText, 'Đêm nay trời mưa nhẹ #TamSuDem');
    });

    test('supports full 5-minute (300000 ms) voice clips and clamps above 5 minutes', () {
      final exact5m = PostVoiceNote.encode(
        text: 'Radio 5 phút',
        voiceUrl: 'https://cdn.dnkradio.app/voice/5m.m4a',
        durationMs: 300000,
      );
      expect(PostVoiceNote.parse(exact5m)?.durationMs, 300000);

      final over5m = PostVoiceNote.encode(
        text: 'Dài hơn 5 phút',
        voiceUrl: 'https://cdn.dnkradio.app/voice/over.m4a',
        durationMs: 420000,
      );
      expect(PostVoiceNote.parse(over5m)?.durationMs, PostVoiceNote.maxDurationMs);
    });

    test('plain posts return null cleanly', () {
      expect(PostVoiceNote.hasVoice('Chào cả nhà DNK Radio!'), isFalse);
      expect(PostVoiceNote.parse('Chào cả nhà DNK Radio!'), isNull);
    });
  });

  group('RealtimeNotificationBannerHost & TrendingVibeStrip widgets', () {
    testWidgets('TrendingVibeStrip renders vibes and invokes hashtag callback', (tester) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendingVibeStrip(
              onSelectHashtag: (t) => picked = t,
            ),
          ),
        ),
      );
      expect(find.textContaining('#TamSuDem'), findsOneWidget);
      await tester.tap(find.textContaining('#TamSuDem'));
      expect(picked, 'TamSuDem');
    });

    testWidgets('RealtimeNotificationBannerHost mounts cleanly around app subtree', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: RealtimeNotificationBannerHost(
            child: Scaffold(body: Center(child: Text('DNK Ready'))),
          ),
        ),
      );
      expect(find.text('DNK Ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
