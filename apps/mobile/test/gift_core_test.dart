import 'dart:io';
import 'dart:typed_data';

import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/security/app_integrity.dart';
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
    test('all 20 official gifts across 4 tiers with contract numbers', () {
      expect(kGiftCatalog.length, 20);
      expect(kGiftCatalog.map((g) => g.code), [
        'gift_flower',
        'gift_bicycle',
        'gift_forever_together',
        'gift_fireworks',
        'gift_raindrop',
        'gift_phin_coffee',
        'gift_dew_rose',
        'gift_firefly_lamp',
        'gift_music_box',
        'gift_rain_umbrella',
        'gift_paper_crane',
        'gift_hoian_lantern',
        'gift_dalat_fireflies',
        'gift_dongson_drum',
        'gift_biolum_camp',
        'gift_cloud_train',
        'gift_countryside_couple',
        'gift_aurora_symphony',
        'gift_galaxy_wedding',
        'gift_campfire_meteor_vip',
      ]);
      expect(kGiftCatalog.map((g) => g.price), [
        1, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10,
        200, 500, 500, 1000,
      ]);
      expect(kGiftCatalog.where((g) => g.price == 500).length, 2);
      expect(kGiftCatalog.where((g) => g.renderType == 'ULTIMATE_VIP_VFX').length, 3);
      expect(isVipGift(kGiftAuroraSymphony), isTrue);
      expect(isVipGift(kGiftGalaxyWedding), isTrue);
      expect(isVipGift(kGiftMeteorVip), isTrue);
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

      // VFX slot played 19 unique VFX gifts + 2 consecutive identical restarts = 21 starts!
      final vfxPlayer = created[1];
      expect(vfxPlayer.starts, 21);

      await e.dispose();
      expect(e.activeRampCount, 0);
    });

    test('all 20 studio gift M4A AAC-LC assets exist (< 1.8 MB total, 0 legacy WAV bloat), stream faststart, and match exact durations', () {
      final audioDir = Directory('assets/gifts/audio');
      expect(audioDir.existsSync(), isTrue);
      // Zero legacy uncompressed WAV bloat may remain in the bundle.
      final leftoverWavs = audioDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.wav'))
          .toList();
      expect(leftoverWavs, isEmpty, reason: 'Legacy .wav files must be removed after AAC-LC M4A compression');

      const expectedDurationsSec = <String, double>{
        kGiftFlower: 2.8,
        kGiftBicycle: 5.0,
        kGiftForeverTogether: 7.8,
        kGiftFireworks: 8.5,
        kGiftRaindrop: 2.4,
        kGiftPhinCoffee: 2.6,
        kGiftDewRose: 2.8,
        kGiftFireflyLamp: 3.0,
        kGiftMusicBox: 4.0,
        kGiftRainUmbrella: 4.5,
        kGiftPaperCrane: 4.2,
        kGiftHoianLantern: 6.5,
        kGiftDalatFireflies: 7.0,
        kGiftDongsonDrum: 7.5,
        kGiftBiolumCamp: 8.0,
        kGiftCloudTrain: 9.0,
        kGiftCountryside: 8.0,
        kGiftAuroraSymphony: 8.5,
        kGiftGalaxyWedding: 12.0,
        kGiftMeteorVip: 12.0,
      };

      var totalBytes = 0;
      for (final gift in kGiftCatalog) {
        final relPath = GiftAudioEngine.assetPathFor(gift.code);
        expect(relPath, endsWith('.m4a'));
        final file = File('assets/$relPath');
        expect(file.existsSync(), isTrue, reason: 'Missing M4A audio asset for ${gift.code}');
        final bytes = file.readAsBytesSync();
        totalBytes += bytes.length;
        expect(bytes.length, greaterThan(20 * 1024), reason: '${gift.code} M4A unexpectedly tiny');
        expect(bytes.length, lessThan(250 * 1024), reason: '${gift.code} M4A unexpectedly large');

        // Verify ISO BMFF MP4/M4A top-level atoms: `ftyp` first, `moov` BEFORE `mdat` (+faststart!).
        final bd = ByteData.sublistView(bytes);
        expect(String.fromCharCodes(bytes.sublist(4, 8)), 'ftyp', reason: '${gift.code} must start with ftyp atom');
        final brand = String.fromCharCodes(bytes.sublist(8, 12));
        expect(['M4A ', 'isom', 'mp42'], contains(brand), reason: '${gift.code} unexpected brand $brand');

        var offset = 0;
        var moovOffset = -1;
        var moovEnd = -1;
        var mdatOffset = -1;
        while (offset + 8 <= bytes.length) {
          final size = bd.getUint32(offset, Endian.big);
          final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
          if (size < 8 || offset + size > bytes.length) break;
          if (type == 'moov') {
            moovOffset = offset;
            moovEnd = offset + size;
          } else if (type == 'mdat') {
            mdatOffset = offset;
          }
          offset += size;
        }
        expect(moovOffset, greaterThan(0), reason: '${gift.code} missing moov atom');
        expect(mdatOffset, greaterThan(0), reason: '${gift.code} missing mdat atom');
        expect(moovOffset, lessThan(mdatOffset), reason: '${gift.code} must use -movflags +faststart (moov before mdat)');

        // Verify AAC (`mp4a`) codec box and `mvhd` duration inside `moov`.
        final moovLatin1 = String.fromCharCodes(bytes.sublist(moovOffset, moovEnd));
        expect(moovLatin1, contains('mp4a'), reason: '${gift.code} must contain AAC-LC mp4a stream');
        final mvhdIdx = moovLatin1.indexOf('mvhd');
        expect(mvhdIdx, greaterThanOrEqualTo(4));
        final mvhdAbs = moovOffset + mvhdIdx - 4;
        final version = bytes[mvhdAbs + 8];
        final timescale = version == 1
            ? bd.getUint32(mvhdAbs + 28, Endian.big)
            : bd.getUint32(mvhdAbs + 20, Endian.big);
        final durationTicks = version == 1
            ? bd.getUint64(mvhdAbs + 32, Endian.big)
            : bd.getUint32(mvhdAbs + 24, Endian.big);
        final durationSec = durationTicks / timescale;
        expect(
          durationSec,
          closeTo(expectedDurationsSec[gift.code]!, 0.08),
          reason: '${gift.code} M4A duration mismatch (got ${durationSec.toStringAsFixed(2)}s)',
        );
      }
      // All 20 studio AAC-LC tracks combined must stay well under 1.8 MB (~1.26 MB).
      expect(totalBytes, lessThan(1800 * 1024));
    });
  });

  group('AppIntegrity & Android Anti-MITM Fortress (v8.5)', () {
    test('enforces HTTPS-only API URLs in release while permitting localhost in debug', () {
      expect(AppIntegrity.isAllowedApiBaseUrl('https://app.dunukha.store', isRelease: true, isWeb: false), isTrue);
      expect(AppIntegrity.isAllowedApiBaseUrl('https://dnk-api-production.up.railway.app', isRelease: true, isWeb: false), isTrue);
      expect(AppIntegrity.isAllowedApiBaseUrl('same-origin', isRelease: true, isWeb: true), isTrue);
      expect(AppIntegrity.isAllowedApiBaseUrl('same-origin', isRelease: true, isWeb: false), isFalse);
      expect(AppIntegrity.isAllowedApiBaseUrl('http://app.dunukha.store', isRelease: true, isWeb: false), isFalse);
      expect(AppIntegrity.isAllowedApiBaseUrl('http://127.0.0.1:8080', isRelease: true, isWeb: false), isFalse);
      expect(AppIntegrity.isAllowedApiBaseUrl('https://169.254.169.254', isRelease: true, isWeb: false), isFalse);
      expect(AppIntegrity.isAllowedApiBaseUrl('http://127.0.0.1:8080', isRelease: false, isWeb: false), isTrue);
      expect(
        () => AppIntegrity.enforceSecureBaseUrl('http://evil.example', isRelease: true, isWeb: false),
        throwsStateError,
      );
    });

    test('zero false positives for clean or sideloaded official release installs; blocks active release tampering', () {
      final cleanOfficial = AppIntegrity.evaluateNativeSignals(
        const <String, Object?>{
          'isDebuggable': false,
          'debuggerAttached': false,
          'fridaDetected': false,
          'suspiciousHookFramework': false,
          'packageName': 'app.dnkradio',
          'installerPackage': null, // Official dunukha.store APK direct install
        },
        isRelease: true,
      );
      expect(cleanOfficial.compromised, isFalse);
      expect(cleanOfficial.blockSensitiveActions, isFalse);

      final fridaInRelease = AppIntegrity.evaluateNativeSignals(
        const <String, Object?>{
          'isDebuggable': false,
          'debuggerAttached': false,
          'fridaDetected': true,
          'suspiciousHookFramework': false,
          'packageName': 'app.dnkradio',
        },
        isRelease: true,
      );
      expect(fridaInRelease.compromised, isTrue);
      expect(fridaInRelease.blockSensitiveActions, isTrue);
      expect(fridaInRelease.reasons, contains('frida_instrumentation'));

      final repackagedDebuggable = AppIntegrity.evaluateNativeSignals(
        const <String, Object?>{
          'isDebuggable': true,
          'debuggerAttached': true,
          'fridaDetected': false,
          'suspiciousHookFramework': false,
          'packageName': 'app.dnkradio.clone',
        },
        isRelease: true,
      );
      expect(repackagedDebuggable.compromised, isTrue);
      expect(repackagedDebuggable.reasons, containsAll(['release_flag_debuggable', 'debugger_attached', 'package_id_mismatch']));

      // Debug builds must NEVER block developers or tests.
      final devDebug = AppIntegrity.evaluateNativeSignals(
        const <String, Object?>{
          'isDebuggable': true,
          'debuggerAttached': true,
          'fridaDetected': false,
          'suspiciousHookFramework': false,
          'packageName': 'app.dnkradio',
        },
        isRelease: false,
      );
      expect(devDebug.compromised, isFalse);
      expect(devDebug.blockSensitiveActions, isFalse);
    });

    test('Android network_security_config.xml strictly blocks cleartext and user MITM proxy CAs in release', () {
      final cfg = File('android/app/src/main/res/xml/network_security_config.xml');
      expect(cfg.existsSync(), isTrue);
      final xml = cfg.readAsStringSync();
      expect(xml, contains('cleartextTrafficPermitted="false"'));
      expect(xml, contains('<certificates src="system"'));
      expect(xml, contains('dunukha.store'));
      // Verify `<base-config>` block itself does NOT trust user-installed CAs.
      final baseMatch = RegExp(r'<base-config[\s\S]*?</base-config>').firstMatch(xml);
      expect(baseMatch, isNotNull);
      expect(baseMatch!.group(0), isNot(contains('src="user"')));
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
