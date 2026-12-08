import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/gift/gift_audio_engine.dart';
import 'package:dnk_radio/features/gift/gift_combo.dart';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/gift/gift_coordinator.dart';
import 'package:dnk_radio/features/gift/gift_effect_queue.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/gift_sender.dart';
import 'package:flutter_test/flutter_test.dart';

User _u(String id, [String? name]) => User(id: id, username: id, displayName: name ?? id);

GiftEvent _ev(
  String eventId,
  String giftId, {
  String sender = 's1',
  String receiver = 'r1',
  int qty = 1,
  String? comboKey,
  int? comboCount,
}) =>
    GiftEvent(
      eventId: eventId,
      roomId: 'room',
      gift: giftById(giftId)!,
      sender: _u(sender),
      receiver: _u(receiver),
      startsAtMs: 0,
      count: qty,
      comboKey: comboKey,
      comboCount: comboCount,
    );

void main() {
  group('gift_config', () {
    test('exactly the 6 official gifts with contract numbers', () {
      expect(kGiftCatalog.length, 6);
      expect(kGiftCatalog.map((g) => g.code), [
        'gift_flower',
        'gift_bicycle',
        'gift_forever_together',
        'gift_fireworks',
        'gift_countryside_couple',
        'gift_campfire_meteor_vip',
      ]);
      expect(kGiftCatalog.map((g) => g.name), [
        'Bông Hoa',
        'Xe Đạp',
        'Mãi Mãi Bên Nhau',
        'Pháo Bông',
        'Bình Yên Đồng Quê',
        'Vũ Điệu Sao Băng (VIP)',
      ]);
      expect(kGiftCatalog.map((g) => g.price), [1, 10, 10, 10, 200, 1000]);
      expect(kGiftCatalog.map((g) => g.durationMs), [3000, 5000, 7800, 8500, 8000, 12000]);
      expect(kGiftCatalog.map((g) => g.priority), [1, 2, 3, 4, 5, 10]);
      expect(kGiftCatalog.map((g) => g.audioVolume), [0.30, 0.40, 0.50, 0.50, 0.55, 0.65]);
      expect(kGiftCatalog.map((g) => g.rarity), ['common', 'rare', 'rare', 'rare', 'epic', 'legendary']);
      expect(kGiftCatalog.map((g) => g.renderType), [
        'COMBO_TOAST',
        'MINI_ANIMATION',
        'FULLSCREEN_ALPHA_VFX',
        'FULLSCREEN_ALPHA_VFX',
        'FULLSCREEN_ALPHA_VFX',
        'ULTIMATE_VIP_VFX',
      ]);
    });

    test('tunables', () {
      expect(kComboWindowMs, 3500);
      expect(kMaxConcurrentToastSlots, 2);
      expect(kHostRevenueShareRatio, 0.70);
      expect(kVfxFadeInMs, 500);
      expect(kVfxFadeOutMs, 800);
      expect(kShaderLumaThreshold, 0.07);
      expect(kShaderSoftness, 0.20);
      expect(kShaderVignetteRadius, 0.76);
      expect(kMaxAudioGainDuringVoice, 0.65);
    });

    test('tolerant GiftDto parsing (id/price aliases)', () {
      final g = GiftDef.fromJson({
        'id': 'gift_bicycle',
        'name': 'Xe Đạp',
        'price': 10,
        'renderType': 'MINI_ANIMATION',
        'durationMs': 5000,
        'priority': 2,
        'audioVolume': 0.4,
      });
      expect(g.code, 'gift_bicycle');
      expect(g.price, 10);
      expect(g.audioVolume, 0.4);
      expect(giftById('rong_anh_sang'), isNull);
    });
  });

  group('ComboTracker', () {
    test('merges by comboKey inside the window and uses server comboCount', () {
      var now = 1000;
      final t = ComboTracker(now: () => now);
      final s1 = t.merge(_ev('e1', kGiftBicycle, comboKey: 'k', comboCount: 1));
      expect(s1.count, 1);
      now += 3000; // < 3500
      final s2 = t.merge(_ev('e2', kGiftBicycle, comboKey: 'k', comboCount: 5));
      expect(identical(s1, s2), isTrue);
      expect(s2.count, 5); // authoritative
      expect(t.slots.length, 1);
      expect(s2.version, 1);
    });

    test('falls back to local increment without comboCount', () {
      var now = 0;
      final t = ComboTracker(now: () => now);
      t.merge(_ev('e1', kGiftBicycle, qty: 2));
      now += 100;
      final s = t.merge(_ev('e2', kGiftBicycle, qty: 3));
      expect(s.count, 5);
    });

    test('expired slot is not extended (TTL)', () {
      var now = 0;
      final t = ComboTracker(now: () => now);
      final a = t.merge(_ev('e1', kGiftFireworks, comboKey: 'k', comboCount: 1));
      now += 3600; // > window
      final b = t.merge(_ev('e2', kGiftFireworks, comboKey: 'k', comboCount: 1));
      expect(identical(a, b), isFalse);
      expect(t.slots.length, 1);
    });

    test('flower lifetime = durationMs, others = combo window', () {
      var now = 0;
      final t = ComboTracker(now: () => now);
      expect(t.merge(_ev('e1', kGiftFlower)).expiresAtMs, 3000);
      expect(t.merge(_ev('e2', kGiftBicycle, sender: 'x')).expiresAtMs, 3500);
      now = 3100;
      expect(t.prune(), isTrue);
      expect(t.slots.length, 1);
    });

    test('slot cap = MAX_CONCURRENT_TOAST_SLOTS (2)', () {
      var now = 0;
      final t = ComboTracker(now: () => now);
      for (var i = 0; i < 5; i++) {
        now += 10;
        t.merge(_ev('e$i', kGiftBicycle, sender: 's$i'));
        expect(t.slots.length <= 2, isTrue);
      }
      expect(t.slots.length, 2);
      expect(t.slots.map((s) => s.event.sender.id), containsAll(['s4']));
    });
  });

  group('PriorityVFXQueueManager', () {
    GiftVfxItem item(String id, int pr) => GiftVfxItem(
          eventId: id,
          giftId: kGiftBicycle,
          priority: pr,
          durationMs: 1000,
          renderType: kRenderMini,
        );

    test('never concurrent; priority 10 jumps to the front (plays right after current)', () {
      final q = PriorityVFXQueueManager();
      final started = <String>[];
      q.current.addListener(() {
        final c = q.current.value;
        if (c != null) started.add(c.eventId);
      });
      q.enqueue(item('a', 2)); // starts immediately
      q.enqueue(item('b', 3));
      q.enqueue(item('c', 3));
      q.enqueue(item('vip', 10));
      expect(q.current.value!.eventId, 'a');
      expect(q.waiting.map((e) => e.eventId), ['vip', 'b', 'c']);
      q.completeCurrent();
      expect(q.current.value!.eventId, 'vip');
      q.completeCurrent();
      expect(q.current.value!.eventId, 'b');
      q.completeCurrent();
      expect(q.current.value!.eventId, 'c');
      q.completeCurrent();
      expect(q.current.value, isNull);
      expect(started, ['a', 'vip', 'b', 'c']);
    });

    test('completeCurrent with stale expectedEventId never skips the next queued gift', () {
      final q = PriorityVFXQueueManager();
      q.enqueue(item('first', 2));
      q.enqueue(item('second', 2));
      expect(q.current.value?.eventId, 'first');
      q.completeCurrent(expectedEventId: 'first');
      expect(q.current.value?.eventId, 'second');
      // Late watchdog / duplicate completion for 'first' must be ignored!
      q.completeCurrent(expectedEventId: 'first');
      expect(q.current.value?.eventId, 'second');
      q.completeCurrent(expectedEventId: 'second');
      expect(q.current.value, isNull);
    });

    test('de-dupes by eventId', () {
      final q = PriorityVFXQueueManager();
      expect(q.enqueue(item('x', 1)), isTrue);
      expect(q.enqueue(item('x', 1)), isFalse);
    });

    test('caps length, dropping lowest priority', () {
      final q = PriorityVFXQueueManager(maxQueueLength: 3);
      q.enqueue(item('cur', 5));
      q.enqueue(item('l1', 1));
      q.enqueue(item('l2', 1));
      q.enqueue(item('m', 3));
      q.enqueue(item('h', 4));
      expect(q.length, 3);
      expect(q.waiting.map((e) => e.eventId), ['h', 'm', 'l1']);
    });
  });

  group('GiftCoordinator', () {
    test('gift:received dedupe by eventId and by comboKey#comboCount', () {
      final c = GiftCoordinator();
      addTearDown(c.dispose);
      final accepted = <String>[];
      c.accepted.listen((e) => accepted.add(e.eventId));
      expect(c.ingest(_ev('e1', kGiftFlower, comboKey: 'k', comboCount: 1)), isTrue);
      // socket echo of the same event
      expect(c.ingest(_ev('e1', kGiftFlower, comboKey: 'k', comboCount: 1)), isFalse);
      // REST echo with a different eventId but same combo position
      expect(c.ingest(_ev('local-1', kGiftFlower, comboKey: 'k', comboCount: 1)), isFalse);
      expect(c.ingest(_ev('e2', kGiftFlower, comboKey: 'k', comboCount: 2)), isTrue);
      expect(accepted, ['e1', 'e2']);
      expect(c.slots.value.single.count, 2);
    });

    test('only the 6 gifts: big ones go to the queue, flower does not; VIP raises ribbon', () {
      final c = GiftCoordinator();
      addTearDown(c.dispose);
      c.ingest(_ev('f', kGiftFlower));
      expect(c.queue.isIdle, isTrue);
      c.ingest(_ev('b', kGiftBicycle, sender: 'x'));
      expect(c.queue.current.value!.giftId, kGiftBicycle);
      c.ingest(_ev('ft', kGiftForeverTogether, sender: 'x'));
      expect(c.queue.waiting.first.giftId, kGiftForeverTogether);
      c.ingest(GiftEvent(
        eventId: 'v',
        roomId: 'room',
        gift: giftById(kGiftMeteorVip)!,
        sender: _u('s', 'Lan'),
        receiver: _u('r', 'Minh'),
        startsAtMs: 0,
      ));
      expect(c.queue.waiting.first.giftId, kGiftMeteorVip);
      expect(c.ribbon.value!.text,
          '🌟 Lan vừa thắp sáng bầu trời bằng Vũ Điệu Sao Băng tặng cho Minh!');
      // an unknown legacy gift is ignored
      final legacy = GiftEvent(
        eventId: 'old',
        roomId: 'room',
        gift: const GiftDef(code: 'rong_anh_sang', name: 'x'),
        sender: _u('s'),
        receiver: _u('r'),
        startsAtMs: 0,
      );
      expect(c.ingest(legacy), isFalse);
    });

    test('consecutive same-gift sends across combo-window resets NEVER silently drop VFX', () {
      var nowMs = 1000;
      final c = GiftCoordinator(now: () => nowMs);
      addTearDown(c.dispose);
      final played = <String>[];
      c.queue.current.addListener(() {
        final cur = c.queue.current.value;
        if (cur != null) played.add('${cur.eventId}:${cur.giftId}');
      });

      const comboKey = 'room:s1:r1:gift_forever_together';
      // Wave 1: 2 consecutive identical sends (comboCount 1, 2)
      expect(c.ingest(_ev('srv-1', kGiftForeverTogether, comboKey: comboKey, comboCount: 1)), isTrue);
      // Duplicate socket + Lane-0 echo of srv-1 must still be deduped!
      expect(c.ingest(_ev('srv-1', kGiftForeverTogether, comboKey: comboKey, comboCount: 1)), isFalse);
      expect(c.ingest(_ev('local-1', kGiftForeverTogether, comboKey: comboKey, comboCount: 1)), isFalse);
      nowMs += 400;
      expect(c.ingest(_ev('srv-2', kGiftForeverTogether, comboKey: comboKey, comboCount: 2)), isTrue);

      // Wave 2: > 3.5 s later, backend resets comboCount back to 1!
      // Previously `_seenCombo` permanently blocked Wave 2 & Wave 3 forever!
      nowMs += 4200;
      expect(c.ingest(_ev('srv-3', kGiftForeverTogether, comboKey: comboKey, comboCount: 1)), isTrue);
      nowMs += 300;
      expect(c.ingest(_ev('srv-4', kGiftForeverTogether, comboKey: comboKey, comboCount: 2)), isTrue);

      // Wave 3: another reset + rapid mixed consecutive gifts (bicycle, fireworks, countryside, VIP)
      nowMs += 4200;
      expect(c.ingest(_ev('srv-5', kGiftForeverTogether, comboKey: comboKey, comboCount: 1)), isTrue);
      expect(c.ingest(_ev('srv-6', kGiftBicycle, comboKey: 'room:s1:r1:gift_bicycle', comboCount: 1)), isTrue);
      nowMs += 4200;
      expect(c.ingest(_ev('srv-7', kGiftBicycle, comboKey: 'room:s1:r1:gift_bicycle', comboCount: 1)), isTrue);
      expect(c.ingest(_ev('srv-8', kGiftFireworks, comboKey: 'room:s1:r1:gift_fireworks', comboCount: 1)), isTrue);
      expect(c.ingest(_ev('srv-9', kGiftCountryside, comboKey: 'room:s1:r1:gift_countryside_couple', comboCount: 1)), isTrue);
      expect(c.ingest(_ev('srv-10', kGiftMeteorVip, comboKey: 'room:s1:r1:gift_campfire_meteor_vip', comboCount: 1)), isTrue);

      // Drain every single queued VFX item cleanly.
      var safety = 0;
      while (c.queue.current.value != null && safety++ < 20) {
        c.queue.completeCurrent(expectedEventId: c.queue.current.value!.eventId);
      }

      expect(played.length, 10, reason: 'Every single consecutive gift must play its VFX (0 dropped!)');
      expect(c.queue.isIdle, isTrue);
    });

    test('anonymous events without eventId still generate unique VFX items', () {
      final c = GiftCoordinator();
      addTearDown(c.dispose);
      expect(c.ingest(_ev('', kGiftBicycle)), isTrue);
      expect(c.ingest(_ev('', kGiftBicycle)), isTrue);
      expect(c.queue.current.value, isNotNull);
      expect(c.queue.waiting.length, 1);
      expect(c.queue.current.value!.eventId, isNot(c.queue.waiting.first.eventId));
    });
  });

  group('GiftSender optimistic wallet', () {
    GiftSender make(GiftTransport t, {int balance = 100}) =>
        GiftSender(transport: t, roomId: 'room', balance: balance);

    test('deducts immediately and applies the server balance', () async {
      late GiftSender s;
      int? during;
      s = make((r) async {
        during = s.balance.value;
        return const GiftSendResponse(balance: 89);
      });
      final out = await s.send(gift: giftById(kGiftBicycle)!, receiverId: 'r');
      expect(during, 90);
      expect(out.ok, isTrue);
      expect(s.balance.value, 89);
    });

    test('rolls back on INSUFFICIENT_COINS (402)', () async {
      final s = make((r) async => throw ApiException(
            code: 'INSUFFICIENT_COINS',
            message: 'no',
            statusCode: 402,
          ));
      final out = await s.send(gift: giftById(kGiftFireworks)!, receiverId: 'r');
      expect(out.status, GiftSendStatus.insufficient);
      expect(s.balance.value, 100);
    });

    test('legacy INSUFFICIENT_DIAMONDS behaves identically', () async {
      final s = make((r) async => throw ApiException(code: 'INSUFFICIENT_DIAMONDS', message: 'no'));
      final out = await s.send(gift: giftById(kGiftBicycle)!, receiverId: 'r');
      expect(out.status, GiftSendStatus.insufficient);
      expect(s.balance.value, 100);
    });

    test('local pre-check blocks without calling the server; ids unique per tap', () async {
      var calls = 0;
      final ids = <String>[];
      final s = make((r) async {
        calls++;
        ids.add(r.clientRequestId);
        return GiftSendResponse(balance: 5);
      }, balance: 5);
      final blocked = await s.send(gift: giftById(kGiftFireworks)!, receiverId: 'r');
      expect(blocked.status, GiftSendStatus.insufficient);
      expect(calls, 0);
      await s.send(gift: giftById(kGiftFlower)!, receiverId: 'r');
      await s.send(gift: giftById(kGiftFlower)!, receiverId: 'r');
      expect(ids.toSet().length, 2);
    });

    test('other errors roll back and report failure', () async {
      final s = make((r) async => throw StateError('boom'));
      final out = await s.send(gift: giftById(kGiftBicycle)!, receiverId: 'r');
      expect(out.status, GiftSendStatus.failed);
      expect(s.balance.value, 100);
    });
  });

  group('GiftAudioEngine policy', () {
    test('volume = min(audioVolume, 0.65), ducked x0.6 while someone speaks', () {
      expect(giftVolumePolicy(audioVolume: 0.3, voiceActive: false), closeTo(0.3, 1e-9));
      expect(giftVolumePolicy(audioVolume: 0.9, voiceActive: false), closeTo(0.65, 1e-9));
      expect(giftVolumePolicy(audioVolume: 0.65, voiceActive: true), closeTo(0.39, 1e-9));
      expect(giftVolumePolicy(audioVolume: 0.4, voiceActive: true), closeTo(0.24, 1e-9));
    });

    test('envelope: 500 ms fade in, 800 ms fade out', () {
      expect(giftEnvelope(0, 5000), 0);
      expect(giftEnvelope(250, 5000), closeTo(0.5, 1e-9));
      expect(giftEnvelope(2500, 5000), 1);
      expect(giftEnvelope(4600, 5000), closeTo(0.5, 1e-9));
      expect(giftEnvelope(5000, 5000), 0);
    });

    test('missing asset / failing player never throws', () async {
      final e = GiftAudioEngine(playerFactory: _ThrowingPlayer.new);
      await e.preload();
      await e.play(kGiftFlower, durationMs: 100, audioVolume: 0.3);
      await e.stopAll();
      await e.dispose();
    });

    test('mobile mode uses <= 2 pooled players, zero periodic setVolume spam, and restarts consecutive identical gifts', () async {
      final created = <_RecordingPlayer>[];
      final e = GiftAudioEngine(
        singleSharedPlayer: false,
        playerFactory: () {
          final p = _RecordingPlayer();
          created.add(p);
          return p;
        },
        voiceActive: () => false,
      );

      // Deferred preload warms ONLY the lightweight toast slot (1 player, not 6!)
      await e.preload();
      expect(e.allocatedPlayerCount, 1);

      // Play all 6 gifts + back-to-back identical `gift_forever_together` (restart: true).
      for (final g in kGiftCatalog) {
        await e.play(g.code, durationMs: 400, audioVolume: g.audioVolume, restart: g.renderType != kRenderComboToast);
      }
      await e.play(kGiftForeverTogether, durationMs: 400, audioVolume: 0.50, restart: true);
      await e.play(kGiftForeverTogether, durationMs: 400, audioVolume: 0.50, restart: true);

      // Mobile pool caps strictly at 2 native players (toast + sequential vfx).
      expect(e.allocatedPlayerCount, 2);
      expect(created.length, 2);

      // Wait 260ms: baked WAV fades mean ZERO periodic Timer setVolume() spam!
      final volCallsBefore = created.fold<int>(0, (sum, p) => sum + p.volumes.length);
      await Future<void>.delayed(const Duration(milliseconds: 260));
      final volCallsAfter = created.fold<int>(0, (sum, p) => sum + p.volumes.length);
      expect(volCallsAfter, volCallsBefore, reason: 'Zero periodic MethodChannel setVolume ticks during playback');

      // VFX slot played 5 unique VFX gifts + 2 consecutive identical restarts = 7 starts!
      final vfxPlayer = created[1];
      expect(vfxPlayer.starts, 7);

      await e.dispose();
      expect(e.activeRampCount, 0);
    });

    test('all 6 studio gift WAV assets exist, decode as 32kHz stereo 16-bit PCM, have lush RMS and clean < -0.5 dBFS headroom', () {
      for (final gift in kGiftCatalog) {
        final file = File('assets/${GiftAudioEngine.assetPathFor(gift.code)}');
        expect(file.existsSync(), isTrue, reason: 'Missing audio asset for ${gift.code}');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(44));
        // Verify RIFF / WAVE header
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
        final bd = ByteData.sublistView(bytes);
        final channels = bd.getUint16(22, Endian.little);
        final sampleRate = bd.getUint32(24, Endian.little);
        final bitsPerSample = bd.getUint16(34, Endian.little);
        expect(channels, 2, reason: '${gift.code} must be stereo');
        expect(sampleRate, 32000, reason: '${gift.code} sample rate');
        expect(bitsPerSample, 16, reason: '${gift.code} 16-bit PCM');

        // Scan PCM samples for peak & RMS & zero-click edges
        var dataOffset = 12;
        var dataLen = 0;
        while (dataOffset + 8 <= bytes.length) {
          final id = String.fromCharCodes(bytes.sublist(dataOffset, dataOffset + 4));
          final len = bd.getUint32(dataOffset + 4, Endian.little);
          if (id == 'data') {
            dataOffset += 8;
            dataLen = len;
            break;
          }
          dataOffset += 8 + len;
        }
        expect(dataLen, greaterThan(0), reason: '${gift.code} missing data chunk');
        final sampleCount = dataLen ~/ 2;
        var maxAbs = 0;
        var sumSq = 0.0;
        for (var i = 0; i < sampleCount; i++) {
          final s = bd.getInt16(dataOffset + i * 2, Endian.little);
          final a = s.abs();
          if (a > maxAbs) maxAbs = a;
          final norm = s / 32767.0;
          sumSq += norm * norm;
        }
        final peakDb = 20.0 * math.log(math.max(maxAbs / 32767.0, 1e-9)) / math.ln10;
        final rmsDb = 20.0 * math.log(math.max(math.sqrt(sumSq / sampleCount), 1e-9)) / math.ln10;
        expect(peakDb, lessThan(-0.5), reason: '${gift.code} peak must stay < -0.5 dBFS (got $peakDb)');
        expect(peakDb, greaterThan(-4.0), reason: '${gift.code} peak too quiet (got $peakDb)');
        expect(rmsDb, greaterThan(-24.0), reason: '${gift.code} RMS too quiet (got $rmsDb)');

        // Baked fade-in & fade-out edges must start & end smoothly at ~0 (zero clicks)
        final firstSample = bd.getInt16(dataOffset, Endian.little).abs();
        final lastSample = bd.getInt16(dataOffset + (sampleCount - 1) * 2, Endian.little).abs();
        expect(firstSample, lessThan(32), reason: '${gift.code} fade-in click');
        expect(lastSample, lessThan(32), reason: '${gift.code} fade-out click');

        if (gift.code == kGiftFireworks) {
          final durationSec = (sampleCount / 2) / sampleRate;
          expect(durationSec, closeTo(8.5, 0.05), reason: 'gift_fireworks.wav must sync 8.50s Saigon countdown');
        }
      }
    });
  });
}

class _RecordingPlayer implements GiftPlayer {
  final List<String> preloaded = <String>[];
  final List<double> volumes = <double>[];
  int starts = 0;
  int stops = 0;
  int disposes = 0;

  @override
  Future<void> dispose() async => disposes++;

  @override
  Future<void> preload(String assetPath) async => preloaded.add(assetPath);

  @override
  Future<void> setVolume(double v) async => volumes.add(v);

  @override
  Future<void> start() async => starts++;

  @override
  Future<void> stop() async => stops++;
}

class _ThrowingPlayer implements GiftPlayer {
  @override
  Future<void> dispose() async => throw StateError('x');
  @override
  Future<void> preload(String assetPath) async => throw StateError('missing');
  @override
  Future<void> setVolume(double v) async => throw StateError('x');
  @override
  Future<void> start() async => throw StateError('x');
  @override
  Future<void> stop() async => throw StateError('x');
}
