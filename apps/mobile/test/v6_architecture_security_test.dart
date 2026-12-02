import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_widgets.dart';
import 'package:dnk_radio/features/gift/vap_pag_gift_queue.dart';
import 'package:dnk_radio/features/live/v6_highload_room_engine.dart';
import 'package:dnk_radio/features/live/widgets/seat_widget.dart';
import 'package:dnk_radio/features/social/v6_social_retention_widgets.dart';
import 'package:dnk_radio/services/audio/media_engine_adapter.dart';
import 'package:dnk_radio/services/audio/mic_profile.dart';

void main() {
  group('v6.0 Dual-Mode Opus + RED/FEC + Headset Mic Priority', () {
    test('Speech Mono vs DJ Music Stereo SDP transformation enforces exact Opus & RED parameters', () {
      const baseSdp = 'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111 63 103\r\n'
          'a=rtpmap:111 opus/48000/2\r\n'
          'a=rtpmap:63 red/48000/2\r\n';

      final speech = DualModeOpusSdpTransformer.transform(
        baseSdp,
        AudioBroadcastMode.speechMono,
      );
      expect(speech, contains('m=audio 9 UDP/TLS/RTP/SAVPF 63 111 103'));
      expect(speech, contains('usedtx=1'));
      expect(speech, contains('useinbandfec=1'));
      expect(speech, contains('stereo=0'));
      expect(speech, contains('maxaveragebitrate=48000'));
      expect(speech, contains('a=fmtp:63 111/111'));

      final music = DualModeOpusSdpTransformer.transform(
        baseSdp,
        AudioBroadcastMode.djMusicStereo,
      );
      expect(music, contains('usedtx=0'));
      expect(music, contains('useinbandfec=1'));
      expect(music, contains('stereo=1;sprop-stereo=1'));
      expect(music, contains('maxaveragebitrate=128000'));
    });

    test('AudioDeviceRouter prefers Wired Headset > Bluetooth Headset > Built-in Mic', () {
      const devices = <AudioInputDevice>[
        AudioInputDevice(id: 'builtin', label: 'Phone Bottom Mic', kind: AudioInputKind.builtinMic),
        AudioInputDevice(id: 'bt', label: 'AirPods Pro', kind: AudioInputKind.bluetoothHeadset),
        AudioInputDevice(id: 'usb', label: 'Wired USB-C Mic', kind: AudioInputKind.wiredHeadset),
      ];
      final chosen = AudioDeviceRouter.chooseBestHeadsetInput(devices);
      expect(chosen?.id, 'usb');

      final btFallback = AudioDeviceRouter.chooseBestHeadsetInput(devices.sublist(0, 2));
      expect(btFallback?.id, 'bt');
    });
  });

  group('v6.0 High-Load 250ms Micro-Batch Decoder & 150-Line ChatRingBuffer', () {
    test('ChatRingBuffer caps RAM strictly at 150 lines under 1,000-message flood', () {
      final buffer = ChatRingBuffer();
      final flood = List<RoomBatchChatLine>.generate(
        1000,
        (i) => RoomBatchChatLine(
          id: 'm_$i',
          userId: 'u_$i',
          displayName: 'User $i',
          kind: 'text',
          text: 'Line $i',
          ts: i,
        ),
      );
      buffer.appendBatch(flood);
      expect(buffer.length, 150);
      expect(buffer.listenable.value.first.id, 'm_850');
      expect(buffer.listenable.value.last.id, 'm_999');
      buffer.dispose();
    });

    test('MicroBatchRoomDecoder enforces monotonic seatVersion and WebRTC <-> LL-HLS tier switch', () async {
      final engine = CloudflareRealtimeSfuAdapter();
      await engine.joinRoom(
        roomId: 'room_10k',
        userId: 'listener_42',
        initialTier: AudioTransportTier.webrtc,
      );
      final decoder = MicroBatchRoomDecoder(
        currentUserId: 'listener_42',
        mediaEngine: engine,
        initialSeatCount: 8,
      );

      // Room scales past 350 listeners -> passive listener moves to LL-HLS CDN
      await decoder.ingestBatchFrame(<String, dynamic>{
        't': 'room:batch',
        'roomId': 'room_10k',
        'tickSeq': 1,
        'listenerCount': 5200,
        'priority': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'tier:switch',
            'payload': <String, dynamic>{
              'passiveTier': 'll_hls',
              'llHlsPlaylistUrl': 'https://hls.dnkradio.app/live/room_10k/index.m3u8',
            },
          },
          <String, dynamic>{
            'kind': 'seat:update',
            'payload': <String, dynamic>{
              'seatVersion': 3,
              'seat': <String, dynamic>{
                'index': 5,
                'status': 'occupied',
                'userId': 'listener_42',
                'displayName': 'Listener 42',
              },
            },
          },
        ],
        'chat': const <Map<String, dynamic>>[],
        'hearts': <String, dynamic>{'delta': 420, 'total': 12500},
      });

      expect(engine.activeTier.value, AudioTransportTier.llHls);
      expect(decoder.seatVersion, 3);
      expect(decoder.seatsNotifier.value[5].userId, 'listener_42');
      expect(decoder.heartDeltaNotifier.value, 420);

      // Stale seatVersion=2 packet must be ignored!
      await decoder.ingestBatchFrame(<String, dynamic>{
        't': 'room:batch',
        'roomId': 'room_10k',
        'tickSeq': 2,
        'priority': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'seat:update',
            'payload': <String, dynamic>{
              'seatVersion': 2,
              'seat': <String, dynamic>{'index': 5, 'status': 'empty'},
            },
          },
          <String, dynamic>{
            'kind': 'tier:switch',
            'payload': <String, dynamic>{
              'promotedUserId': 'listener_42',
              'assignedTier': 'webrtc',
            },
          },
        ],
      });

      expect(decoder.seatsNotifier.value[5].status, 'occupied');
      expect(engine.activeTier.value, AudioTransportTier.webrtc);

      decoder.dispose();
      await engine.dispose();
    });
  });

  group('v6.0 Sequential GPU-Safe VAP/PAG Gift Queue & Following Bar Live Dot', () {
    test('VapPagGiftPlaybackQueue plays max 1 VAP video at a time and orders pending by value', () {
      final queue = VapPagGiftPlaybackQueue();
      final marquees = <String>[];
      final sub = queue.globalMarqueeStream.stream.listen((e) => marquees.add(e.giftCode));

      queue.enqueue(
        const VapPagGiftPlayRequest(
          eventId: 'e1',
          giftCode: 'phao_hoa_sai_gon',
          giftName: 'Pháo Hoa Đêm Sài Gòn',
          diamonds: 499,
          renderer: AlphaGiftRenderer.vap,
          durationMs: 5000,
          senderId: 'u1',
          senderDisplayName: 'Lan',
          enqueuedAtMs: 100,
        ),
      );
      queue.enqueue(
        const VapPagGiftPlayRequest(
          eventId: 'e2',
          giftCode: 'sieu_xe_neon',
          giftName: 'Siêu Xe Thể Thao Neon',
          diamonds: 1999,
          renderer: AlphaGiftRenderer.vap,
          durationMs: 7000,
          senderId: 'u2',
          senderDisplayName: 'Minh',
          senderAvatarUrl: 'https://cdn.dnkradio.app/a.webp',
          vapxPersonalized: true,
          enqueuedAtMs: 110,
        ),
      );
      queue.enqueue(
        const VapPagGiftPlayRequest(
          eventId: 'e3',
          giftCode: 'rong_anh_sang',
          giftName: 'Rồng Ánh Sáng',
          diamonds: 4999,
          renderer: AlphaGiftRenderer.vap,
          durationMs: 9000,
          senderId: 'u3',
          senderDisplayName: 'Hùng',
          globalMarquee: true,
          enqueuedAtMs: 120,
        ),
      );

      // e1 started immediately; e3 (4999) must jump ahead of e2 (1999) in the pending queue!
      expect(queue.activeVapGift.value?.giftCode, 'phao_hoa_sai_gon');
      expect(queue.pendingVapCount, 2);

      queue.completeCurrentVap();
      expect(queue.activeVapGift.value?.giftCode, 'rong_anh_sang');

      queue.completeCurrentVap();
      expect(queue.activeVapGift.value?.giftCode, 'sieu_xe_neon');
      expect(
        queue.activeVapGift.value?.vapxSlotPayload['[sender_name]'],
        'Minh',
      );

      sub.cancel();
      queue.dispose();
    });

    testWidgets('FollowingLiveDotBar jumps directly to /live/room on 1 tap', (tester) async {
      String? jumpedRoomId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FollowingLiveDotBar(
              items: const [
                LiveFollowedDjItem(
                  roomId: 'room_direct_99',
                  userId: 'dj_1',
                  displayName: 'DJ Thảo',
                  roomTitle: 'Đêm Acoustic',
                ),
              ],
              onJumpDirectlyToRoom: (id) => jumpedRoomId = id,
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('live_dot_room_direct_99')), findsOneWidget);
      await tester.tap(find.text('DJ Thảo'));
      expect(jumpedRoomId, 'room_direct_99');
    });

    testWidgets('VoiceProfileTagsWrap renders all 14 VN traits & DjSoundboardSheet triggers Opus/FX', (tester) async {
      String? votedTag;
      AudioBroadcastMode? switchedMode;
      String? fxTriggered;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  VoiceProfileTagsWrap(
                    tallies: const {'tram_am': 7},
                    onVote: (code) => votedTag = code,
                  ),
                  DjSoundboardSheet(
                    currentMode: AudioBroadcastMode.speechMono,
                    onModeChanged: (m) => switchedMode = m,
                    onTriggerFx: (fx) => fxTriggered = fx,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(kVietnameseVoiceTags14.length, 14);
      expect(find.text('Trầm ấm (7)'), findsOneWidget);
      await tester.tap(find.text('Trầm ấm (7)'));
      expect(votedTag, 'tram_am');

      await tester.tap(find.text('Nhạc/Hát Stereo 128k'));
      expect(switchedMode, AudioBroadcastMode.djMusicStereo);

      await tester.tap(find.text('Nhạc nền Lofi Mưa'));
      expect(fxTriggered, 'lofi_rain');
    });

    test('MicProfile.djMusicStereoChain disables speech NS/AGC/AEC for studio singing', () {
      final chain = MicProfile.djMusicStereoChain();
      expect(chain, isNotEmpty);
      expect(chain.first.channelCount, 2);
      for (final profile in chain) {
        expect(profile.echoCancellation, isFalse);
        expect(profile.noiseSuppression, isFalse);
        expect(profile.autoGainControl, isFalse);
      }
    });

    testWidgets('SeatRow renders 8 dynamic guest seats with locked & hostMuted badges', (tester) async {
      final seats = List<Seat>.generate(
        8,
        (i) => i == 2
            ? Seat(index: i, state: 'locked', locked: true)
            : i == 7
                ? Seat(
                    index: i,
                    state: 'occupied',
                    user: const User(id: 'u8', username: 'ca_si', displayName: 'Ca Sĩ'),
                    hostMuted: true,
                    micMuted: true,
                  )
                : Seat(index: i, state: 'empty'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SeatRow(
                seats: seats,
                myId: 'me',
                isDjViewer: false,
                onSeatTap: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.byType(SeatView), findsNWidgets(8));
      expect(find.text('Đã khoá'), findsOneWidget);
      expect(find.text('Ca Sĩ'), findsOneWidget);
    });

    testWidgets('DM Live Room Invite Card & Voice Bubble 1x->1.5x->2x speed toggle work cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DmTextBubble(
                  mine: true,
                  message: const DmMessage(
                    id: 'dm1',
                    conversationId: 'c1',
                    senderId: 'u1',
                    type: 'text',
                    text: 'Vào nghe nhạc cùng mình nhé!\ndnkradio://live/room_acoustic_88',
                  ),
                ),
                DmVoiceBubble(
                  mine: false,
                  message: const DmMessage(
                    id: 'dm2',
                    conversationId: 'c1',
                    senderId: 'u2',
                    type: 'voice',
                    durationMs: 15000,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Vào nghe Phòng Live ngay ›'), findsOneWidget);
      expect(find.text('1x'), findsOneWidget);
      await tester.tap(find.text('1x'));
      await tester.pump();
      expect(find.text('1.5x'), findsOneWidget);
      await tester.tap(find.text('1.5x'));
      await tester.pump();
      expect(find.text('2x'), findsOneWidget);
    });
  });
}
