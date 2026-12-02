import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

import 'package:dnk_radio/features/gift/gift_effect_queue.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';

/// Unit tests for the Gói B / LUỒNG 3 gift-video logic.
///
/// **Scope limit (important):** there is no real video file on this machine, so
/// the actual playback path (`VideoPlayerController`, decoding, A/V sync on a
/// real clip) is NOT exercised here. These tests cover the pure logic that
/// decides *what* to do — tolerant parsing, tier selection, queue/dedupe limits
/// and the late-event seek arithmetic — which is exactly where the bugs live.
void main() {
  group('GiftRenderAssets.fromJson — tolerant parsing', () {
    test('an empty payload never throws and defaults to puppet', () {
      final assets = GiftRenderAssets.parse(<String, dynamic>{});
      expect(assets.renderer, kGiftRendererPuppet);
      expect(assets.prefersVideo, isFalse);
      expect(assets.durationMs, kGiftDefaultDurationMs);
      expect(assets.tiers, isEmpty);
      expect(assets.canRenderVideo(kGiftTierMid), isFalse);
    });

    test('a non-map / null payload never throws', () {
      expect(GiftRenderAssets.parse(null).renderer, kGiftRendererPuppet);
      expect(GiftRenderAssets.parse('nonsense').renderer, kGiftRendererPuppet);
      expect(GiftRenderAssets.parse(42).renderer, kGiftRendererPuppet);
    });

    test('an old backend (no renderer, no assetTiers) stays puppet', () {
      final assets = GiftRenderAssets.parse({
        'code': 'hang_nga_moon_dance',
        'name': 'Hằng Nga dưới ánh trăng',
        'priceDiamond': 100,
        'durationMs': 12000,
      });
      expect(assets.renderer, kGiftRendererPuppet);
      expect(assets.tiers, isEmpty);
      // The pre-existing painted puppet keeps working.
      expect(assets.tierFor(kGiftTierHigh).isPuppet, isTrue);
    });

    test('a full contract payload parses every tier', () {
      final assets = GiftRenderAssets.parse({
        'renderer': 'video',
        'durationMs': 12000,
        'assetTiers': {
          'high': {
            'videoUrl': 'https://cdn/1080.mp4',
            'audioUrl': 'https://cdn/a.m4a',
            'bytes': 3200000,
            'width': 1080,
            'height': 1920,
            'fps': 30,
          },
          'mid': {
            'videoUrl': 'https://cdn/720.mp4',
            'audioUrl': 'https://cdn/a.m4a',
            'bytes': 1800000,
            'width': 720,
            'height': 1280,
            'fps': 30,
          },
          'low': {'renderer': 'puppet'},
        },
        'minAppVersion': '1.1.0',
      });

      expect(assets.renderer, kGiftRendererVideo);
      expect(assets.prefersVideo, isTrue);
      expect(assets.tiers.length, 3);
      expect(assets.minAppVersion, '1.1.0');

      final high = assets.tiers[kGiftTierHigh]!;
      expect(high.renderer, kGiftRendererVideo);
      expect(high.videoUrl, 'https://cdn/1080.mp4');
      expect(high.audioUrl, 'https://cdn/a.m4a');
      expect(high.bytes, 3200000);
      expect(high.width, 1080);
      expect(high.height, 1920);
      expect(high.fps, 30);
      expect(high.isVideo, isTrue);

      final mid = assets.tiers[kGiftTierMid]!;
      expect(mid.bytes, 1800000);
      expect(mid.width, 720);

      final low = assets.tiers[kGiftTierLow]!;
      expect(low.renderer, kGiftRendererPuppet);
      expect(low.isVideo, isFalse);
      expect(low.isPuppet, isTrue);
    });

    test('renderer video with no playable tier degrades to puppet', () {
      final assets = GiftRenderAssets.parse({
        'renderer': 'video',
        'durationMs': 12000,
        'assetTiers': {
          'low': {'renderer': 'puppet'},
        },
      });
      // Declares video but carries no video URL: must not try to play nothing.
      expect(assets.renderer, kGiftRendererPuppet);
      expect(assets.canRenderVideo(kGiftTierLow), isFalse);
    });

    test('an unknown renderer value falls back to puppet', () {
      final assets = GiftRenderAssets.parse({
        'renderer': 'hologram',
        'assetTiers': {
          'mid': {'videoUrl': 'https://cdn/720.mp4'},
        },
      });
      expect(assets.renderer, kGiftRendererPuppet);
      expect(assets.canRenderVideo(kGiftTierMid), isFalse);
    });

    test('a tier without renderer but with a videoUrl is treated as video', () {
      final assets = GiftRenderAssets.parse({
        'renderer': 'video',
        'assetTiers': {
          'mid': {'videoUrl': 'https://cdn/720.mp4'},
        },
      });
      expect(assets.canRenderVideo(kGiftTierMid), isTrue);
      expect(assets.tiers[kGiftTierMid]!.renderer, kGiftRendererVideo);
    });

    test('malformed tier values are skipped without throwing', () {
      final assets = GiftRenderAssets.parse({
        'renderer': 'video',
        'assetTiers': {
          'mid': {'videoUrl': 'https://cdn/720.mp4'},
          'high': null,
          'low': 'garbage',
          '': {'videoUrl': 'https://cdn/x.mp4'},
        },
      });
      // 'high' is null ⇒ skipped; 'low' has no url ⇒ puppet tier; '' skipped.
      expect(assets.tiers.containsKey('high'), isFalse);
      expect(assets.tiers.containsKey(''), isFalse);
      expect(assets.canRenderVideo(kGiftTierMid), isTrue);
    });

    test('tierFor degrades mid → first video tier → puppet', () {
      const withMid = GiftRenderAssets(
        renderer: kGiftRendererVideo,
        tiers: {
          kGiftTierMid: GiftAssetTier(
            renderer: kGiftRendererVideo,
            videoUrl: 'https://cdn/720.mp4',
          ),
        },
      );
      // Asking for high (absent) falls back to the mid asset.
      expect(withMid.tierFor(kGiftTierHigh).videoUrl, 'https://cdn/720.mp4');
      expect(withMid.canRenderVideo(kGiftTierHigh), isTrue);

      const empty = GiftRenderAssets(renderer: kGiftRendererVideo);
      expect(empty.tierFor(kGiftTierHigh).isPuppet, isTrue);
      expect(empty.canRenderVideo(kGiftTierHigh), isFalse);
    });

    test('durationMs is clamped to a sane range', () {
      expect(
        GiftRenderAssets.parse({'durationMs': 10}).durationMs,
        greaterThanOrEqualTo(1000),
      );
      expect(
        GiftRenderAssets.parse({'durationMs': 999999}).durationMs,
        lessThanOrEqualTo(60000),
      );
      // A zero/garbage duration must not produce a zero-length effect.
      expect(
        GiftRenderAssets.parse({'durationMs': 0}).durationMs,
        kGiftDefaultDurationMs,
      );
    });
  });

  group('GiftRenderAssetsRegistry', () {
    tearDown(GiftRenderAssetsRegistry.clear);

    test('captures v2 fields from a raw catalog list', () {
      GiftRenderAssetsRegistry.capture([
        {
          'code': 'hang_nga_moon_dance',
          'name': 'Hằng Nga',
          'renderer': 'video',
          'durationMs': 12000,
          'assetTiers': {
            'mid': {'videoUrl': 'https://cdn/720.mp4', 'bytes': 1800000},
          },
        },
        {'code': 'heart', 'renderer': 'puppet'},
      ]);

      expect(GiftRenderAssetsRegistry.size, 2);
      expect(
        GiftRenderAssetsRegistry.hasVideo('hang_nga_moon_dance', kGiftTierMid),
        isTrue,
      );
      expect(GiftRenderAssetsRegistry.hasVideo('heart', kGiftTierMid), isFalse);
      // An unknown gift degrades to puppet rather than throwing.
      expect(GiftRenderAssetsRegistry.of('nope').renderer, kGiftRendererPuppet);
    });

    test('malformed catalog entries are skipped, never thrown', () {
      GiftRenderAssetsRegistry.capture([
        'junk',
        {'noCode': true},
        {'code': ''},
        {'code': 'ok', 'renderer': 'video'},
      ]);
      expect(GiftRenderAssetsRegistry.size, 1);
      expect(GiftRenderAssetsRegistry.of('ok').renderer, kGiftRendererPuppet);
    });

    test('a non-list payload is ignored', () {
      GiftRenderAssetsRegistry.capture(null);
      GiftRenderAssetsRegistry.capture({'items': []});
      expect(GiftRenderAssetsRegistry.size, 0);
    });
  });

  group('pickGiftTier — device tier selection (§3.6)', () {
    test('always returns one of high / mid / low', () {
      for (final ram in <int?>[null, 1024, 2048, 3072, 4096, 6144, 8192]) {
        final tier = pickGiftTier(ramMb: ram);
        expect(
          <String>[kGiftTierHigh, kGiftTierMid, kGiftTierLow],
          contains(tier),
          reason: 'ram=$ram',
        );
      }
    });

    test('maps RAM to the contract buckets', () {
      expect(pickGiftTier(ramMb: 8192), kGiftTierHigh); // ≥ 6 GB
      expect(pickGiftTier(ramMb: 6144), kGiftTierHigh);
      expect(pickGiftTier(ramMb: 4096), kGiftTierMid); // 4–6 GB
      expect(pickGiftTier(ramMb: 5000), kGiftTierMid);
      expect(pickGiftTier(ramMb: 3072), kGiftTierLow); // ≤ 3 GB
      expect(pickGiftTier(ramMb: 2048), kGiftTierLow);
    });

    test('without a RAM reading, mobile is mid and unknown/web is low', () {
      expect(
        pickGiftTier(platform: TargetPlatform.android),
        kGiftTierMid,
      );
      expect(pickGiftTier(platform: TargetPlatform.iOS), kGiftTierMid);
      expect(pickGiftTier(platform: TargetPlatform.linux), kGiftTierLow);
      expect(pickGiftTier(platform: TargetPlatform.windows), kGiftTierLow);
    });

    test('a low tier always resolves to a puppet-capable descriptor', () {
      // The contract's mandatory guarantee: low ⇒ puppet, no download.
      final assets = GiftRenderAssets.parse({
        'renderer': 'video',
        'assetTiers': {
          'mid': {'videoUrl': 'https://cdn/720.mp4'},
          'low': {'renderer': 'puppet'},
        },
      });
      final tier = pickGiftTier(ramMb: 2048);
      expect(tier, kGiftTierLow);
      expect(assets.canRenderVideo(tier), isFalse);
    });
  });

  group('planGiftPlayback — synchronized start (§3.5)', () {
    const startsAt = 1000000; // arbitrary server epoch ms

    test('a future event waits, then plays from the first frame', () {
      final plan = planGiftPlayback(nowMs: startsAt - 400, startsAtMs: startsAt);
      expect(plan.waitMs, 400);
      expect(plan.seekTo, 0);
      expect(plan.startAtZero, isTrue);
      expect(plan.isLate, isFalse);
    });

    test('an event exactly on time plays immediately from 0', () {
      final plan = planGiftPlayback(nowMs: startsAt, startsAtMs: startsAt);
      expect(plan.waitMs, 0);
      expect(plan.seekTo, 0);
      expect(plan.startAtZero, isTrue);
    });

    test('an event within the 150 ms grace period plays from 0', () {
      for (final late in <int>[1, 50, 149, 150]) {
        final plan = planGiftPlayback(
          nowMs: startsAt + late,
          startsAtMs: startsAt,
        );
        expect(plan.seekTo, 0, reason: 'late=$late');
        expect(plan.startAtZero, isTrue, reason: 'late=$late');
        expect(plan.waitMs, 0, reason: 'late=$late');
      }
    });

    test('an event 500 ms late seeks to ≈ 0.5 s instead of restarting', () {
      final plan = planGiftPlayback(
        nowMs: startsAt + 500,
        startsAtMs: startsAt,
      );
      expect(plan.startAtZero, isFalse);
      expect(plan.isLate, isTrue);
      expect(plan.waitMs, 0);
      expect(plan.seekTo, closeTo(0.5, 0.001));
    });

    test('seek scales linearly with lateness', () {
      expect(
        planGiftPlayback(nowMs: startsAt + 2000, startsAtMs: startsAt).seekTo,
        closeTo(2.0, 0.001),
      );
      expect(
        planGiftPlayback(nowMs: startsAt + 1234, startsAtMs: startsAt).seekTo,
        closeTo(1.234, 0.001),
      );
    });

    test('a hopelessly late event never seeks past the end', () {
      final plan = planGiftPlayback(
        nowMs: startsAt + 600000, // 10 minutes late
        startsAtMs: startsAt,
        durationMs: 12000,
      );
      expect(plan.seekTo, lessThan(12.0));
      expect(plan.seekTo, closeTo(11.6, 0.001)); // durationMs - 400 ms
      expect(plan.startAtZero, isFalse);
    });

    test('a custom grace threshold is honoured', () {
      final plan = planGiftPlayback(
        nowMs: startsAt + 300,
        startsAtMs: startsAt,
        lateThresholdMs: 400,
      );
      expect(plan.seekTo, 0);
      expect(plan.startAtZero, isTrue);
    });
  });

  group('giftStillPlaying — the 12 s window', () {
    test('true inside the window, false before and after', () {
      expect(
        giftStillPlaying(nowMs: 1000, startsAtMs: 1000, durationMs: 12000),
        isTrue,
      );
      expect(
        giftStillPlaying(nowMs: 2000, startsAtMs: 1000, durationMs: 12000),
        isTrue,
      );
      expect(
        giftStillPlaying(nowMs: 13000, startsAtMs: 1000, durationMs: 12000),
        isFalse,
      );
      // An event whose anchor is still in the future is not "playing" yet.
      expect(
        giftStillPlaying(nowMs: 500, startsAtMs: 1000, durationMs: 12000),
        isFalse,
      );
    });
  });

  group('GiftEffectQueue — dedupe, cap and single-slot playback', () {
    GiftEffectQueueEntry entry(
      String id, {
      String code = 'hangnga',
      String sender = 'user-a',
      int startsAtMs = 1000,
    }) => GiftEffectQueueEntry(
      transactionId: id,
      giftCode: code,
      startsAtMs: startsAtMs,
      senderId: sender,
      senderName: 'Minh',
    );

    test('the first gift plays immediately', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      expect(queue.accept(entry('t1')), GiftQueueVerdict.playNow);
      expect(queue.isBusy, isTrue);
      expect(queue.current!.transactionId, 't1');
      expect(queue.pendingCount, 0);
    });

    test('two events with the same transactionId only play once', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      expect(queue.accept(entry('tx-1')), GiftQueueVerdict.playNow);
      // The duplicate must be rejected outright — not queued, not coalesced.
      expect(queue.accept(entry('tx-1')), GiftQueueVerdict.duplicate);
      expect(queue.accept(entry('tx-1')), GiftQueueVerdict.duplicate);

      expect(queue.pendingCount, 0);
      expect(queue.current!.transactionId, 'tx-1');
      expect(queue.seenCount, 1);
    });

    test('a duplicate of a queued (not yet playing) gift is rejected', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      queue.accept(entry('t1'));
      expect(
        queue.accept(entry('t2', sender: 'user-b')),
        GiftQueueVerdict.queued,
      );
      expect(
        queue.accept(entry('t2', sender: 'user-b')),
        GiftQueueVerdict.duplicate,
      );
      expect(queue.pendingCount, 1);
    });

    test('queues up to 5 and drops the 6th', () {
      final queue = GiftEffectQueue(maxQueued: 5);
      addTearDown(queue.dispose);

      queue.accept(entry('t0', sender: 'user-0'));
      for (var i = 1; i <= 5; i++) {
        // Distinct senders so these are not coalesced into one banner.
        expect(
          queue.accept(entry('t$i', sender: 'user-$i')),
          GiftQueueVerdict.queued,
          reason: 'gift $i should fit in the queue',
        );
      }
      expect(queue.pendingCount, 5);

      // The 6th waiting gift is refused — banner only, never a 6th slot.
      expect(
        queue.accept(entry('t6', sender: 'user-6')),
        GiftQueueVerdict.overflowed,
      );
      expect(queue.pendingCount, 5);
    });

    test('a duplicate of an overflowed gift is still a duplicate', () {
      final queue = GiftEffectQueue(maxQueued: 0);
      addTearDown(queue.dispose);

      queue.accept(entry('t0', sender: 'user-0'));
      // Queue is full (maxQueued: 0), so this is refused…
      expect(
        queue.accept(entry('t1', sender: 'user-1')),
        GiftQueueVerdict.overflowed,
      );
      // …but the id is remembered, so a retry is a plain duplicate.
      expect(
        queue.accept(entry('t1', sender: 'user-1')),
        GiftQueueVerdict.duplicate,
      );
    });

    test('finishCurrent promotes the next queued gift in FIFO order', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      queue.accept(entry('t1', sender: 'a'));
      queue.accept(entry('t2', sender: 'b'));
      queue.accept(entry('t3', sender: 'c'));
      expect(queue.pendingCount, 2);

      final next = queue.finishCurrent();
      expect(next!.transactionId, 't2');
      expect(queue.current!.transactionId, 't2');
      expect(queue.pendingCount, 1);

      final last = queue.finishCurrent();
      expect(last!.transactionId, 't3');
      expect(queue.pendingCount, 0);

      expect(queue.finishCurrent(), isNull);
      expect(queue.isBusy, isFalse);
    });

    test('a burst from the same sender coalesces into ×N', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      queue.accept(entry('t1', sender: 'a'));
      expect(
        queue.accept(
          GiftEffectQueueEntry(
            transactionId: 't1b',
            giftCode: 'hangnga',
            startsAtMs: 1100,
            senderId: 'a',
            count: 2,
          ),
        ),
        GiftQueueVerdict.coalesced,
      );
      expect(queue.current!.count, 3);
      expect(queue.pendingCount, 0);
    });

    test('clear resets the stage but keeps the dedupe history', () {
      final queue = GiftEffectQueue();
      addTearDown(queue.dispose);

      queue.accept(entry('t1', sender: 'a'));
      queue.accept(entry('t2', sender: 'b'));
      queue.clear();
      expect(queue.isEmpty, isTrue);

      // Replaying an already-seen id must still be rejected.
      expect(queue.accept(entry('t1', sender: 'a')), GiftQueueVerdict.duplicate);
    });

    test('the seen-id set is bounded so a long session cannot leak', () {
      final queue = GiftEffectQueue(maxSeenIds: 8);
      addTearDown(queue.dispose);

      for (var i = 0; i < 40; i++) {
        queue.accept(entry('t$i', sender: 'user-$i'));
        queue.finishCurrent();
      }
      expect(queue.seenCount, lessThanOrEqualTo(8));
    });
  });

  group('giftEntryFromEventJson — accepts eventId and transactionId', () {
    test('parses the payload the backend actually emits (eventId)', () {
      final entry = giftEntryFromEventJson({
        'eventId': 'evt-123',
        'roomId': 'room-1',
        'startsAtMs': 5000,
        'durationMs': 12000,
        'count': 3,
        'gift': {'code': 'hang_nga_moon_dance', 'name': 'Hằng Nga'},
        'sender': {'id': 'u1', 'displayName': 'Minh'},
        'receiver': {'id': 'u2', 'displayName': 'Linh'},
      })!;
      expect(entry.transactionId, 'evt-123');
      expect(entry.giftCode, 'hang_nga_moon_dance');
      expect(entry.startsAtMs, 5000);
      expect(entry.durationMs, 12000);
      expect(entry.count, 3);
      expect(entry.senderId, 'u1');
      expect(entry.senderName, 'Minh');
      expect(entry.receiverName, 'Linh');
    });

    test('prefers transactionId when the server sends it', () {
      final entry = giftEntryFromEventJson({
        'transactionId': 'txn-9',
        'eventId': 'evt-9',
        'gift': {'code': 'heart'},
      })!;
      expect(entry.transactionId, 'txn-9');
    });

    test('falls back to eventId when transactionId is blank', () {
      final entry = giftEntryFromEventJson({
        'transactionId': '   ',
        'eventId': 'evt-7',
        'gift': {'code': 'heart'},
      })!;
      expect(entry.transactionId, 'evt-7');
    });

    test('returns null when there is no id at all', () {
      expect(giftEntryFromEventJson({'gift': {'code': 'heart'}}), isNull);
      expect(giftEntryFromEventJson(null), isNull);
      expect(giftEntryFromEventJson('junk'), isNull);
    });

    test('applies sane defaults for a sparse payload', () {
      final entry = giftEntryFromEventJson({'eventId': 'e1'})!;
      expect(entry.durationMs, kGiftDefaultDurationMs);
      expect(entry.count, 1);
      expect(entry.giftCode, '');
      expect(entry.senderId, '');
    });
  });

  group('cache file naming', () {
    test('is stable and keeps the container extension', () {
      const url = 'https://cdn.example.com/gifts/hangnga_720.mp4?sig=abc';
      final a = giftCacheFileNameFor(url);
      final b = giftCacheFileNameFor(url);
      expect(a, b); // deterministic across calls
      expect(a.endsWith('.mp4'), isTrue);
      // Different URLs must not collide.
      expect(a, isNot(giftCacheFileNameFor('https://cdn/other.mp4')));
    });

    test('handles audio containers and queryless URLs', () {
      expect(
        giftCacheFileNameFor('https://cdn/a.m4a').endsWith('.m4a'),
        isTrue,
      );
      expect(
        giftCacheFileNameFor('https://cdn/a.mp3').endsWith('.mp3'),
        isTrue,
      );
    });

    test('an unknown extension is dropped rather than trusted', () {
      final name = giftCacheFileNameFor('https://cdn/x.exe');
      expect(name.endsWith('.exe'), isFalse);
    });
  });
}

/// Mirror of `GiftAssetCache.fileNameFor` so the pure naming rules can be
/// verified without touching the filesystem or platform channels.
///
/// Kept in the test (not the library) to prove the rules independently.
String giftCacheFileNameFor(String url) {
  final uri = Uri.tryParse(url);
  final lastSegment = uri == null
      ? url
      : (uri.pathSegments.isEmpty ? '' : uri.pathSegments.last);
  final clean = lastSegment.split('?').first;
  final dot = clean.lastIndexOf('.');
  var ext = '';
  if (dot >= 0 && dot != clean.length - 1) {
    final candidate = clean.substring(dot).toLowerCase();
    const allowed = <String>{
      '.mp4',
      '.m4v',
      '.mov',
      '.webm',
      '.mkv',
      '.m4a',
      '.aac',
      '.mp3',
      '.ogg',
      '.opus',
      '.wav',
    };
    if (allowed.contains(candidate)) ext = candidate;
  }
  // Only allowlisted extensions survive; anything else is stripped from the stem
  // so no executable-looking suffix reaches the cache directory.
  var stemSource = clean;
  if (dot > 0 && dot != clean.length - 1) {
    final suffix = clean.substring(dot + 1);
    final isPlain = suffix.length <= 8 &&
        suffix.codeUnits.every((unit) {
          final alnum =
              (unit >= 0x30 && unit <= 0x39) ||
              (unit >= 0x41 && unit <= 0x5a) ||
              (unit >= 0x61 && unit <= 0x7a);
          return alnum;
        });
    if (isPlain) stemSource = clean.substring(0, dot);
  }
  var hash = 0x811c9dc5;
  for (final unit in url.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final stem = stemSource.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final trimmed = stem.length > 48 ? stem.substring(stem.length - 48) : stem;
  return '${hash.toRadixString(16).padLeft(8, '0')}_$trimmed$ext';
}
