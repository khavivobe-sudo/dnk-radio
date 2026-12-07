import 'dart:convert';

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
import 'package:dnk_radio/features/chat/dm_chat_page.dart';
import 'package:dnk_radio/features/chat/dm_e2ee.dart';
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_recorder.dart';
import 'package:dnk_radio/features/live/widgets/petal_fairy_banner.dart';
import 'package:dnk_radio/features/vip/vip_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _hex(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _toHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('E2EE Cryptography — RFC 7748 (X25519) & RFC 8439 (ChaCha20-Poly1305)', () {
    test('X25519 matches official RFC 7748 Section 5.2 & Section 6.1 test vectors', () {
      // RFC 7748 §5.2 Vector 1
      final k1 = _hex('a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4');
      final u1 = _hex('e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c');
      expect(
        _toHex(X25519.scalarMult(k1, u1)),
        'c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552',
      );

      // RFC 7748 §5.2 Vector 2
      final k2 = _hex('4b66e9d4d1b4673c5ad22691957d6af5c11b6421e0ea01d42ca4169e7918ba0d');
      final u2 = _hex('e5210f12786811d3f4b7959d0538ae2c31dbe7106fc03c3efc4cd549c715a493');
      expect(
        _toHex(X25519.scalarMult(k2, u2)),
        '95cbde9476e8907d7aade45cb4b873f88b595a68799fa152e6f8f7647aac7957',
      );

      // RFC 7748 §6.1 Alice / Bob Key Agreement
      final alicePriv = _hex('77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a');
      final bobPriv = _hex('5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb');
      final alicePub = X25519.publicKeyFromSecret(alicePriv);
      final bobPub = X25519.publicKeyFromSecret(bobPriv);

      expect(_toHex(alicePub), '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a');
      expect(_toHex(bobPub), 'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f');

      final sharedA = X25519.scalarMult(alicePriv, bobPub);
      final sharedB = X25519.scalarMult(bobPriv, alicePub);
      expect(_toHex(sharedA), '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742');
      expect(sharedA, equals(sharedB));
    });

    test('ChaCha20-Poly1305 AEAD matches official RFC 8439 Section 2.8.2 Sunscreen vector', () {
      final key = _hex(
        '808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f',
      );
      final nonce = _hex('070000004041424344454647');
      final aad = _hex('50515253c0c1c2c3c4c5c6c7');
      final plaintext = Uint8List.fromList(
        utf8.encode(
          "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.",
        ),
      );

      final sealed = ChaCha20Poly1305.seal(
        key32: key,
        nonce12: nonce,
        plaintext: plaintext,
        aad: aad,
      );
      final expectedCipherAndTag = _hex(
        'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6'
        '3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36'
        '92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc'
        '3ff4def08e4b7a9de576d26586cec64b6116'
        '1ae10b594f09e26a7e902ecbd0600691',
      );
      expect(_toHex(sealed), _toHex(expectedCipherAndTag));

      final opened = ChaCha20Poly1305.open(
        key32: key,
        nonce12: nonce,
        combined: sealed,
        aad: aad,
      );
      expect(opened, equals(plaintext));
    });

    test('DmE2eeVault encrypts/decrypts Vietnamese Unicode & strictly rejects tampering or wrong AAD', () {
      final vault = DmE2eeVault.instance;
      vault.clearMemoryCache();

      final aliceSecret = X25519.generateSecretScalar();
      final alicePub = X25519.publicKeyFromSecret(aliceSecret);
      final bobSecret = X25519.generateSecretScalar();
      final bobPub = X25519.publicKeyFromSecret(bobSecret);

      const convId = 'conv-e2ee-test-001';
      const secretText = 'Xin chào! Tin nhắn bí mật 100% bảo mật đầu cuối 🔒✨';

      final env = vault.encryptText(
        mySecret: aliceSecret,
        myPublicKey: alicePub,
        peerPublicKey: bobPub,
        conversationId: convId,
        plaintext: secretText,
      );
      expect(env, isNotNull);
      // Ciphertext must not contain plaintext substring
      expect(env!.ciphertextB64.contains('Xin chào'), isFalse);

      // Bob decrypts identically
      final bobDecrypted = vault.decryptText(
        messageId: 'msg-1',
        mySecret: bobSecret,
        counterpartPublicKey: alicePub,
        conversationId: convId,
        ciphertextB64: env.ciphertextB64,
        nonceB64: env.nonceB64,
      );
      expect(bobDecrypted, secretText);

      // Alice also decrypts her own sent message using Bob's public key
      final aliceDecrypted = vault.decryptText(
        messageId: 'msg-1-self',
        mySecret: aliceSecret,
        counterpartPublicKey: bobPub,
        conversationId: convId,
        ciphertextB64: env.ciphertextB64,
        nonceB64: env.nonceB64,
      );
      expect(aliceDecrypted, secretText);

      // Flipping 1 bit in ciphertext MUST fail Poly1305 AEAD verification!
      final tamperedBytes = Uint8List.fromList(base64Decode(env.ciphertextB64));
      tamperedBytes[0] ^= 0x01;
      final tamperedDecrypt = vault.decryptText(
        messageId: 'msg-tampered',
        mySecret: bobSecret,
        counterpartPublicKey: alicePub,
        conversationId: convId,
        ciphertextB64: base64Encode(tamperedBytes),
        nonceB64: env.nonceB64,
      );
      expect(tamperedDecrypt, isNull);

      // Replaying ciphertext into a DIFFERENT conversation MUST fail AAD check!
      final wrongConvDecrypt = vault.decryptText(
        messageId: 'msg-wrong-conv',
        mySecret: bobSecret,
        counterpartPublicKey: alicePub,
        conversationId: 'conv-other-999',
        ciphertextB64: env.ciphertextB64,
        nonceB64: env.nonceB64,
      );
      expect(wrongConvDecrypt, isNull);

      // Safety number is symmetric (identical on Alice's and Bob's devices)
      final snA = DmE2eeVault.safetyNumber(alicePub, bobPub);
      final snB = DmE2eeVault.safetyNumber(bobPub, alicePub);
      expect(snA, equals(snB));
      expect(snA.split(' ').length, 12);
    });

    test('DmE2eeVault cache isolates distinct secrets sharing the same clamped first byte', () {
      final vault = DmE2eeVault.instance;
      vault.clearMemoryCache();

      final secretA = X25519.clampScalar(Uint8List.fromList(List<int>.generate(32, (i) => i == 0 ? 0x48 : i + 1)));
      final secretB = X25519.clampScalar(Uint8List.fromList(List<int>.generate(32, (i) => i == 0 ? 0x48 : i + 99)));
      expect(secretA[0], equals(secretB[0]));

      final pubA = X25519.publicKeyFromSecret(secretA);
      final pubB = X25519.publicKeyFromSecret(secretB);
      final bobSecret = X25519.generateSecretScalar();
      final bobPub = X25519.publicKeyFromSecret(bobSecret);

      const convId = 'conv-cache-collision-check';
      final envA = vault.encryptText(
        mySecret: secretA,
        myPublicKey: pubA,
        peerPublicKey: bobPub,
        conversationId: convId,
        plaintext: 'Message from Secret A',
      )!;
      final envB = vault.encryptText(
        mySecret: secretB,
        myPublicKey: pubB,
        peerPublicKey: bobPub,
        conversationId: convId,
        plaintext: 'Message from Secret B',
      )!;

      // Bob must decrypt envA with pubA, and envB with pubB (and cross-decryption MUST fail!)
      expect(
        vault.decryptText(
          messageId: 'ca1',
          mySecret: bobSecret,
          counterpartPublicKey: pubA,
          conversationId: convId,
          ciphertextB64: envA.ciphertextB64,
          nonceB64: envA.nonceB64,
        ),
        'Message from Secret A',
      );
      expect(
        vault.decryptText(
          messageId: 'cb1',
          mySecret: bobSecret,
          counterpartPublicKey: pubB,
          conversationId: convId,
          ciphertextB64: envB.ciphertextB64,
          nonceB64: envB.nonceB64,
        ),
        'Message from Secret B',
      );
      expect(
        vault.decryptText(
          messageId: 'cross-fail',
          mySecret: bobSecret,
          counterpartPublicKey: pubA,
          conversationId: convId,
          ciphertextB64: envB.ciphertextB64,
          nonceB64: envB.nonceB64,
        ),
        isNull,
      );
    });
  });

  group('Voice Hold-to-Record & Self-Room Banner Regression Tests', () {
    testWidgets('PetalFairyBanner hides Vào phòng pill when viewer is already inside target room',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PetalFairyBanner(
              currentRoomId: 'room-same-99',
              item: const GlobalBannerItem(
                id: 'vip-gift-same',
                kind: 'vip_gift',
                badgeLabel: 'QUÀ VIP ĐỘC QUYỀN',
                roomId: 'room-same-99',
                roomTitle: 'Phòng Hiện Tại',
                message: 'Test message',
                durationMs: 4000,
              ),
              onTapRoom: (_, _) => tapped = true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Vào phòng'), findsNothing);
      expect(tapped, isFalse);
    });

    testWidgets('DmChatPage hold-to-record keeps mic GestureDetector mounted and sends voice on finger release',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final fakeRec = _FakeVoiceRecorder();
      voiceRecorderFactoryOverride = () => fakeRec;

      // Stub permission_handler channel so Permission.microphone.request() grants cleanly.
      const permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permChannel, (call) async {
        if (call.method == 'requestPermissions') {
          return <int, int>{7: 1}; // Permission.microphone (7) -> granted (1)
        }
        return 1;
      });
      addTearDown(() {
        voiceRecorderFactoryOverride = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(permChannel, null);
      });

      final api = _VoiceTestFakeApi(store);
      final settings = AppSettings(store);
      await settings.load();
      final sock = SocketClient(clock: api.clock);
      final connectivity = ConnectivityState();
      final mini = MiniPlayerState();
      final services = AppServices(
        store: store,
        api: api,
        socket: sock,
        settings: settings,
        flags: FeatureFlags(),
        connectivity: connectivity,
        miniPlayer: mini,
      );
      final auth = AuthState(
        api: api,
        socket: sock,
        store: store,
        settings: settings,
      );
      addTearDown(() {
        sock.dispose();
        connectivity.dispose();
        LivePresence.instance.reset();
      });

      final conv = DmConversation.parse(
        {
          'id': 'c-voice-test',
          'otherUser': {'id': 'u-peer', 'username': 'peer', 'displayName': 'Peer'},
        },
        myId: 'u-me',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MultiProvider(
            providers: [
              Provider<AppServices>.value(value: services),
              ChangeNotifierProvider<AuthState>.value(value: auth),
              ChangeNotifierProvider<MiniPlayerState>.value(value: mini),
            ],
            child: child!,
          ),
          home: DmChatPage(conversation: conv, myId: 'u-me'),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }

      final micFinder = find.byKey(const ValueKey<String>('dm-mic-button'));
      expect(micFinder, findsOneWidget);

      // Press and HOLD the mic button past long-press threshold (~550ms) so `_recording`
      // transitions from false -> true, wait >500ms, then RELEASE finger!
      final gesture = await tester.startGesture(tester.getCenter(micFinder));
      await tester.pump(const Duration(milliseconds: 650));
      expect(fakeRec.startCalls, 1);

      // Hold for ~550ms of real wall time so elapsedMs >= 450ms!
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 550)));
      await tester.pump(const Duration(milliseconds: 100));

      // Release finger: MUST fire onLongPressEnd -> recorder.stop() -> voice message sent!
      await gesture.up();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }

      expect(fakeRec.stopCalls, 1, reason: 'onLongPressEnd MUST fire on release without GestureDetector unmount!');
      expect(fakeRec.cancelCalls, 0);
      expect(api.sentVoicePayloads.length, 1);
      expect(api.sentVoicePayloads.first['type'], 'voice');

      // Now test slide-left-to-cancel: hold -> drag left -95px -> release MUST cancel without sending!
      final gesture2 = await tester.startGesture(tester.getCenter(micFinder));
      await tester.pump(const Duration(milliseconds: 650));
      expect(fakeRec.startCalls, 2);
      await gesture2.moveBy(const Offset(-95, 0));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture2.up();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }

      expect(fakeRec.cancelCalls, 1, reason: 'Sliding left must cancel recording cleanly on release');
      expect(fakeRec.stopCalls, 1, reason: 'Cancelled recording must NOT call stop() or upload');
      expect(api.sentVoicePayloads.length, 1);
    });
  });

  group('Luxury PetalFairyBanner & Shared-Clock VipChatBadge', () {
    testWidgets('PetalFairyBanner renders petals & fairy dust, handles room jump tap, expires cleanly',
        (tester) async {
      String? jumpedRoomId;
      var expired = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: PetalFairyBanner(
                  item: const GlobalBannerItem(
                    id: 'vip-gift-1',
                    kind: 'vip_gift',
                    badgeLabel: 'QUÀ VIP ĐỘC QUYỀN',
                    giftEmoji: '🌠',
                    roomId: 'room-target-77',
                    roomTitle: 'Đêm Nhạc Tây Nguyên',
                    message: 'Đại Gia vừa tặng Vũ Điệu Sao Băng VIP đến DJ Lan Anh!',
                    durationMs: 3000,
                    theme: PetalBannerTheme.celestialSakura,
                  ),
                  onTapRoom: (roomId, _) => jumpedRoomId = roomId,
                  onExpired: () => expired = true,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.text('QUÀ VIP ĐỘC QUYỀN'), findsOneWidget);
      expect(find.text('Vào phòng'), findsOneWidget);

      await tester.tap(find.text('Vào phòng'));
      await tester.pump();
      expect(jumpedRoomId, 'room-target-77');

      await tester.pump(const Duration(milliseconds: 2800));
      expect(expired, isTrue);
    });

    testWidgets('30 VipChatBadge widgets (VIP 1..VIP 10) share a single shimmer clock with zero errors',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < 30; i++) VipChatBadge(level: (i % 10) + 1),
              ],
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('VIP 10'), findsNWidgets(3));
      expect(find.text('VIP 1'), findsNWidgets(3));
    });
  });
}

class _FakeVoiceRecorder implements VoiceRecorder {
  int startCalls = 0;
  int stopCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<VoiceClip?> stop() async {
    stopCalls++;
    return VoiceClip(
      bytes: Uint8List.fromList(const <int>[0, 1, 2, 3, 4, 5, 6, 7]),
      mimeType: 'audio/mp4',
    );
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
  }
}

class _VoiceTestFakeApi extends ApiClient {
  _VoiceTestFakeApi(LocalStore store)
    : super(baseUrl: 'http://127.0.0.1:1', store: store);

  final List<Map<String, dynamic>> sentVoicePayloads = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> raw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    if (method == 'GET' && path.endsWith('/messages')) {
      return <String, dynamic>{'items': <dynamic>[]};
    }
    if (method == 'GET' && path.endsWith('/pins')) {
      return <String, dynamic>{'items': <dynamic>[]};
    }
    if (method == 'GET' && path.startsWith('/api/v1/e2ee/keys/')) {
      return <String, dynamic>{'key': null};
    }
    if (method == 'PUT' && path == '/api/v1/e2ee/keys') {
      return <String, dynamic>{'key': body};
    }
    if (method == 'POST' && path == '/api/v1/media') {
      return <String, dynamic>{
        'url': '/uploads/test-voice.m4a',
        'media': <String, dynamic>{'url': '/uploads/test-voice.m4a'},
      };
    }
    if (method == 'POST' && path.endsWith('/messages')) {
      final b = body ?? <String, dynamic>{};
      if (b['type'] == 'voice') {
        sentVoicePayloads.add(b);
      }
      return <String, dynamic>{
        'message': <String, dynamic>{
          'id': 'voice-srv-1',
          'conversationId': 'c-voice-test',
          'senderId': 'u-me',
          'type': b['type'] ?? 'voice',
          'text': '',
          'mediaUrl': b['mediaUrl'],
          'durationMs': b['durationMs'] ?? 1000,
          'createdAt': DateTime.now().toIso8601String(),
        },
      };
    }
    return <String, dynamic>{'ok': true};
  }
}
