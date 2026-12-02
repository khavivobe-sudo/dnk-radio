import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/gift/gift_catalog_sheet.dart';
import 'package:dnk_radio/features/gift/gift_effect_host.dart';
import 'package:dnk_radio/features/gift/gift_icons.dart';
import 'package:dnk_radio/features/gift/gift_safe_zone.dart';
import 'package:dnk_radio/features/gift/gift_sound_service.dart';
import 'package:dnk_radio/features/gift/gift_video_effect.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:dnk_radio/features/gift/painted/painted_registry.dart';
import 'package:dnk_radio/features/gift/painted/vap_vector_scenes.dart';
import 'package:dnk_radio/features/gift/painted/vap_vector_scenes_wave2.dart';
import 'package:dnk_radio/features/gift/painted/yyeva_small_scenes.dart';
import 'package:dnk_radio/features/gift/tiered_combo_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const allYyevaCodes = <String>[
    // Small Tier (Combo Ladder — 512x512 / 750x750 @ 24fps)
    'hoahong',
    'timbay',
    'bongbay_tinhyeu',
    'hopnhan_nho',
    // Medium Tier (Safe-Zone 9:16 @ 24fps)
    'canhdong_gio',
    'mua_saobang',
    'hoiuc_muathu',
    'capdoi_tinhyeu',
    'chuyendoita',
    // Luxury / VIP Tier (Full Safe-Zone 9:16 @ 24fps)
    'phaohoa_ruc_ro',
    'totinh_langman',
    'thienduong_cotich',
    'sieuxe_neon',
    'vutru_nganha',
    'duthuyen_hoanggia',
    'rong_anhsang',
  ];

  const senderA = User(id: 'u-a', username: 'an', displayName: 'Minh An');
  const senderB = User(id: 'u-b', username: 'vy', displayName: 'Khánh Vy');
  const dj = User(id: 'u-dj', username: 'dj', displayName: 'DJ Hà My');

  GiftEvent makeEvent({
    required String id,
    required GiftDef gift,
    User sender = senderA,
    int count = 1,
    int startsAtMs = 1000,
  }) =>
      GiftEvent(
        eventId: id,
        roomId: 'room-yyeva',
        gift: gift,
        sender: sender,
        receiver: dj,
        startsAtMs: startsAtMs,
        count: count,
        durationMs: 4000,
      );

  test('LivestreamSafeZone strictly excludes Top 12%, Bottom 34%, Right 12%, Left 4%', () {
    const screen = Size(1080, 1920);
    final safe = LivestreamSafeZone.rectFor(screen);
    expect(safe.left, closeTo(43.2, 0.5));
    expect(safe.top, closeTo(230.4, 0.5));
    expect(safe.right, closeTo(950.4, 0.5));
    expect(safe.bottom, closeTo(1267.2, 0.5));
    expect(LivestreamSafeZone.bannerBottomInset(screen), greaterThan(1920 * 0.34));
  });

  test('isSplitAlphaVapSize & isSquareSmallSplitAlphaSize detect YYEVA geometries', () {
    // Small Tier square side-by-side
    expect(isSplitAlphaVapSize(const Size(1024, 512)), isTrue);
    expect(isSquareSmallSplitAlphaSize(const Size(1024, 512)), isTrue);
    expect(isSquareSmallSplitAlphaSize(const Size(1500, 750)), isTrue);
    expect(isSquareSmallSplitAlphaSize(const Size(768, 384)), isTrue);

    // Medium/Luxury 9:16 portrait side-by-side
    expect(isSplitAlphaVapSize(const Size(1500, 1334)), isTrue);
    expect(isSquareSmallSplitAlphaSize(const Size(1500, 1334)), isFalse);
    expect(isSplitAlphaVapSize(const Size(1080, 960)), isTrue);
    expect(isSquareSmallSplitAlphaSize(const Size(1080, 960)), isFalse);

    // Legacy non-split portrait clips
    expect(isSplitAlphaVapSize(const Size(1080, 1920)), isFalse);
    expect(isSplitAlphaVapSize(Size.zero), isFalse);
  });

  // v7.0.0 added three alpha vector gifts (Dâng Hoa / Soi Trăng / Vũ Khúc Cổ
  // Trang). They are bundled YYEVA clips, so they belong in the count, and they
  // deliberately have NO painted fallback scene: their low tier is the generic
  // puppet, and a hand-authored transparent scene per gift would be a second
  // asset to keep in sync for no visible benefit.
  const v7AlphaGiftCodes = <String>[
    'tang_hoa', 'soi_trang', 'co_trang_mua',
    // v8.0.0
    'hoa_anh_dao', 'cau_vong_sao', 'phao_dang', 'den_long',
  ];

  test('all 24 YYEVA 24fps gifts are registered with transparent backdrops, icons & bundled assets', () {
    expect(kBundledVapAssetPaths.length, 24);
    for (final code in allYyevaCodes) {
      expect(kBundledVapAssetPaths.containsKey(code), isTrue,
          reason: '$code must have a bundled 24fps YYEVA asset');
      final scene = PaintedGiftAssets.videoFallbackFor(code);
      expect(scene, isNotNull, reason: '$code must have a transparent Safe-Zone fallback');
      expect(scene!.transparentBackdrop, isTrue,
          reason: '$code must preserve transparent Live Room background');
      expect(scene.drawBudget, lessThanOrEqualTo(60));
      expect(GiftGlyph.forCode(code), isNotNull,
          reason: '$code must have a bespoke vector shop icon');
    }
    // The v7 alpha gifts ship as clips with the puppet low tier — assert they are
    // bundled and have a shop icon, but not that they own a painted scene.
    for (final code in v7AlphaGiftCodes) {
      expect(kBundledVapAssetPaths.containsKey(code), isTrue,
          reason: '$code must have a bundled YYEVA clip');
      expect(GiftGlyph.forCode(code), isNotNull, reason: '$code must have a shop icon');
      expect(PaintedGiftAssets.videoFallbackFor(code), isNull,
          reason: '$code has no painted scene by design; its low tier is the puppet');
    }
    // The flagship clip is bundled too (it was missing from this list before v7).
    expect(kBundledVapAssetPaths.containsKey('dnk_universe'), isTrue);
  });

  test('all 17 transparent Safe-Zone scenes paint smoothly across t ∈ [0..1] without throwing', () {
    final scenes = <PaintedGiftScene>[
      ...YyevaSmallGiftScenes.all,
      ...VapVectorGiftScenes.all,
      ...VapVectorGiftScenesWave2.all,
    ];
    expect(scenes.length, 17);
    for (final scene in scenes) {
      for (final t in const [0.0, 0.15, 0.45, 0.75, 1.0]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        scene.paint(canvas, const Size(390, 844), t, PaintedDetail.medium);
        final pic = recorder.endRecording();
        pic.dispose();
      }
    }
  });

  test('TieredGiftQueueController enforces Light Combo + Overload Drop + Serial onFinished->clear->playNext', () {
    var clearCalls = 0;
    final ctrl = TieredGiftQueueController(
      maxSmallBurstsPerSecond: 3,
      onBeforePlayNext: () => clearCalls++,
    );
    addTearDown(ctrl.dispose);

    const smallRose = GiftDef(code: 'hoahong', name: 'Bông Hồng Đỏ', diamonds: 1, rarity: 'common');
    const medMeadow = GiftDef(code: 'canhdong_gio', name: 'Cánh Đồng Hoa Gió', diamonds: 269, rarity: 'epic');
    const luxDragon = GiftDef(code: 'rong_anhsang', name: 'Rồng Ánh Sáng', diamonds: 2699, rarity: 'legendary');

    // 1. Small Tier rapid-fire combos coalesce into single banner & drop visuals on flood (>3/s)
    expect(ctrl.enqueue(makeEvent(id: 's1', gift: smallRose, count: 1), nowMs: 1000), isTrue);
    expect(ctrl.enqueue(makeEvent(id: 's2', gift: smallRose, count: 5), nowMs: 1100), isTrue);
    expect(ctrl.enqueue(makeEvent(id: 's3', gift: smallRose, count: 4), nowMs: 1200), isTrue);
    expect(ctrl.enqueue(makeEvent(id: 's4', gift: smallRose, count: 10), nowMs: 1300), isFalse); // shed!
    expect(ctrl.droppedSmallAnimations, 1);
    expect(ctrl.comboBanners.length, 1);
    expect(ctrl.comboBanners.first.count, 20); // 1+5+4+10 = 20 preserved accurately
    expect(ctrl.isPlaying, isFalse); // never blocks Heavy Serial Channel!

    // 2. Heavy Serial Channel: maxConcurrent = 1, Luxury prioritizes ahead of Medium
    ctrl.enqueue(makeEvent(id: 'm1', gift: medMeadow, startsAtMs: 2000));
    expect(ctrl.isPlaying, isTrue);
    expect(ctrl.activeHeavy?.eventId, 'm1');

    ctrl.enqueue(makeEvent(id: 'm2', gift: medMeadow, sender: senderB, startsAtMs: 2100));
    ctrl.enqueue(makeEvent(id: 'l1', gift: luxDragon, sender: senderB, startsAtMs: 2200));
    expect(ctrl.giftQueue.first.eventId, 'l1', reason: 'Luxury must sort ahead of queued Medium');

    // 3. Strict lifecycle: onFinished() -> clear() -> playNext()
    ctrl.onFinished();
    expect(clearCalls, 1);
    expect(ctrl.activeHeavy?.eventId, 'l1');
    ctrl.onFinished();
    expect(clearCalls, 2);
    expect(ctrl.activeHeavy?.eventId, 'm2');
    ctrl.onFinished();
    expect(clearCalls, 3);
    expect(ctrl.isPlaying, isFalse);
    expect(ctrl.activeHeavy, isNull);
  });

  testWidgets('GiftEffectHost routes Small Combo to TieredComboBannerStack and honors staticFallback degradation',
      (tester) async {
    final prevMode = giftDegradationMode.value;
    addTearDown(() => giftDegradationMode.value = prevMode);

    final clock = ClockSync()..applyServerTime(DateTime.now().millisecondsSinceEpoch);
    final events = StreamController<GiftEvent>.broadcast();
    addTearDown(events.close);

    await tester.pumpWidget(
      MaterialApp(
        home: GiftEffectHost(
          events: events.stream,
          clock: clock,
          muted: true,
          enableVideo: false,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    const smallRose = GiftDef(code: 'hoahong', name: 'Bông Hồng Đỏ', diamonds: 1, rarity: 'common');
    events.add(makeEvent(id: 'rose-1', gift: smallRose, count: 1, startsAtMs: clock.nowMs - 50));
    events.add(makeEvent(id: 'rose-2', gift: smallRose, count: 9, startsAtMs: clock.nowMs - 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(TieredComboBannerStack), findsOneWidget);
    expect(find.text('×10'), findsOneWidget);

    // Switch to staticFallback degradation mode -> Luxury gift renders lightweight static card
    giftDegradationMode.value = GiftDegradationMode.staticFallback;
    const luxDragon = GiftDef(
      code: 'rong_anhsang',
      name: 'Rồng Ánh Sáng Vũ Trụ',
      diamonds: 2699,
      rarity: 'legendary',
      effect: 'video_rong_anhsang',
    );
    events.add(makeEvent(id: 'lux-static', gift: luxDragon, startsAtMs: clock.nowMs - 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('Rồng Ánh Sáng Vũ Trụ'), findsOneWidget);
    expect(find.byType(PaintedGiftPlayer), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('GiftCatalogSheet displays 3-tier ladder tabs, Degradation toggle, COMBO/QUÀ TRUNG/SIÊU QUÀ VIP & Safe Zone preview',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final prevMode = giftDegradationMode.value;
    addTearDown(() => giftDegradationMode.value = prevMode);
    giftDegradationMode.value = GiftDegradationMode.full;

    final sampleGifts = <GiftDef>[
      const GiftDef(
        code: 'hoahong',
        name: 'Bông Hồng Đỏ',
        description: 'Combo hoa hồng nhanh',
        diamonds: 1,
        emoji: '🌹',
        effect: 'video_hoahong',
        rarity: 'common',
      ),
      const GiftDef(
        code: 'hoiuc_muathu',
        name: 'Hồi Ức Mùa Thu',
        description: 'Băng phim vàng & lá phong mùa thu',
        diamonds: 449,
        emoji: '🍁',
        effect: 'video_hoiuc_muathu',
        rarity: 'epic',
      ),
      const GiftDef(
        code: 'thienduong_cotich',
        name: 'Thiên Đường Cổ Tích',
        description: 'Lâu đài pha lê trên mây & bướm tiên',
        diamonds: 1299,
        emoji: '🏰',
        effect: 'video_thienduong_cotich',
        rarity: 'legendary',
      ),
      const GiftDef(
        code: 'rong_anhsang',
        name: 'Rồng Ánh Sáng Vũ Trụ',
        description: 'Thần long vàng-ngọc lam siêu quà VIP',
        diamonds: 2699,
        emoji: '🐉',
        effect: 'video_rong_anhsang',
        rarity: 'legendary',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                GiftCatalogSheet.showSelection(
                  context,
                  gifts: sampleGifts,
                  balance: 10000,
                  unlimited: false,
                  receiverName: 'DJ Hà My',
                );
              },
              child: const Text('Mở quà'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở quà'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 3-tier ladder tabs + degradation toggle visible
    expect(find.text('Tất cả'), findsOneWidget);
    expect(find.text('Quà nhỏ'), findsOneWidget);
    expect(find.text('Quà trung'), findsOneWidget);
    expect(find.text('Siêu quà'), findsOneWidget);
    expect(find.text('COMBO'), findsWidgets);
    expect(find.text('QUÀ TRUNG'), findsOneWidget);
    expect(find.text('YYEVA 24FPS'), findsWidgets);
    expect(find.textContaining('Đầy đủ (GPU YYEVA)'), findsOneWidget);

    // Toggle degradation mode -> cycles to reduced
    await tester.tap(find.text('Đổi'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(giftDegradationMode.value, GiftDegradationMode.reduced);

    // Scroll horizontal theme bar so Siêu quà is centered, then tap it
    await tester.ensureVisible(find.text('Siêu quà'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Siêu quà'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('SIÊU QUÀ VIP'), findsOneWidget);
    expect(find.text('Bông Hồng Đỏ'), findsNothing);

    // Filter by Cổ tích -> only Thiên Đường Cổ Tích remains visible
    await tester.drag(find.text('Siêu quà'), const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.text('Cổ tích'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Cổ tích'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Thiên Đường Cổ Tích'), findsOneWidget);
    expect(find.text('Hồi Ức Mùa Thu'), findsNothing);

    // Tap "Xem thử" to open Safe-Zone live preview modal
    await tester.tap(find.text('Xem thử').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Xem thử · Thiên Đường Cổ Tích'), findsOneWidget);
    expect(find.text('SAFE ZONE 9:16'), findsOneWidget);
  });

  group('DNK Universe Flagship Luxury Gift (dnk_universe)', () {
    test('DnkUniverseMaskSpec locks exact YYEVA mask_image & mask_text coordinates + timeline', () {
      const refSize = Size(750, 1334);
      final avatarCenter = DnkUniverseMaskSpec.maskImageCenterFor(refSize);
      expect(avatarCenter.dx, closeTo(750 * 0.46, 0.01));
      expect(avatarCenter.dy, closeTo(1334 * 0.39, 0.01));
      expect(DnkUniverseMaskSpec.maskImageDiameterFor(refSize), closeTo(144.0, 0.01));
      expect(DnkUniverseMaskSpec.maskImageStartFrame, 60);
      expect(DnkUniverseMaskSpec.maskImageEndFrame, 108);
      expect(DnkUniverseMaskSpec.isMaskImageActive(2.49), isFalse);
      expect(DnkUniverseMaskSpec.isMaskImageActive(3.50), isTrue);
      expect(DnkUniverseMaskSpec.isMaskImageActive(4.51), isFalse);

      final textBand = DnkUniverseMaskSpec.maskTextBandFor(refSize);
      expect(textBand.top, closeTo(740.0, 0.01));
      expect(textBand.bottom, closeTo(792.0, 0.01));
      expect(textBand.width, lessThanOrEqualTo(580.0));
      expect(textBand.right, lessThanOrEqualTo(750 * 0.88 + 0.01));
      expect(DnkUniverseMaskSpec.maskTextStartFrame, 108);
      expect(DnkUniverseMaskSpec.maskTextEndFrame, 156);
      expect(DnkUniverseMaskSpec.isMaskTextActive(4.49), isFalse);
      expect(DnkUniverseMaskSpec.isMaskTextActive(5.50), isTrue);
      expect(DnkUniverseMaskSpec.isMaskTextActive(6.51), isFalse);
    });

    test('bundled dnk_universe media assets & SFX exist under strict size budgets', () {
      const checks = <String, int>{
        // v7.1.0 — only the 720p clip ships. The 1080p variants were removed from
        // the bundle: `kBundledVapAssetPaths` points every gift at its `_720`
        // file, so the 1080 clips were 17 MB of dead weight (a 1080p tier is
        // still available from `/gift-assets` for a device that asks for it).
        'assets/gift-video/dnk_universe_720.mp4': 1536 * 1024,
        'assets/gift-video/dnk_universe_badge.png': 60 * 1024,
        'assets/gift-video/dnk_universe_icon.webp': 35 * 1024,
        'assets/audio/dnk_universe.m4a': 200 * 1024,
      };
      for (final entry in checks.entries) {
        final f = File(entry.key);
        expect(f.existsSync(), isTrue, reason: '${entry.key} must exist');
        final bytes = f.lengthSync();
        expect(bytes, greaterThan(1024), reason: '${entry.key} non-empty');
        expect(bytes, lessThanOrEqualTo(entry.value),
            reason: '${entry.key} ($bytes B) must stay <= ${entry.value} B');
      }
      // The 1080 tier must NOT be bundled — it is streamed, not shipped.
      expect(
        File('assets/gift-video/dnk_universe_1080.mp4').existsSync(),
        isFalse,
        reason: 'the 1080p tier must not ship in the APK (streamed from /gift-assets)',
      );
      expect(GiftSoundService.dnkUniverseAsset, 'audio/dnk_universe.m4a');
      expect(kMegaVipGiftCodes.contains('dnk_universe'), isTrue);
    });

    testWidgets('DnkUniverseMaskOverlay displays mask_image (2.5-4.5s) then mask_text (4.5-6.5s)',
        (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const dnkGift = GiftDef(
        code: 'dnk_universe',
        name: 'DNK Universe',
        diamonds: 2899,
        rarity: 'legendary',
        effect: 'video_dnk_universe',
      );
      final event = makeEvent(id: 'dnk-mask-1', gift: dnkGift, sender: senderA);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DnkUniverseMaskOverlay(event: event, elapsedSec: 3.5)),
        ),
      );
      expect(find.byKey(const ValueKey<String>('dnk-universe-mask-image')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('dnk-universe-mask-text')), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DnkUniverseMaskOverlay(event: event, elapsedSec: 5.5)),
        ),
      );
      expect(find.byKey(const ValueKey<String>('dnk-universe-mask-image')), findsNothing);
      expect(find.byKey(const ValueKey<String>('dnk-universe-mask-text')), findsOneWidget);
      expect(find.text('Minh An'), findsOneWidget);
      expect(find.text('DJ Hà My'), findsOneWidget);
    });

    testWidgets('dnk_universe degrades cleanly across Mượt (reduced) & Tĩnh (staticFallback) modes',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final clock = ClockSync()..applyServerTime(DateTime.now().millisecondsSinceEpoch);
      final controller = StreamController<GiftEvent>.broadcast();
      addTearDown(controller.close);
      final oldMode = giftDegradationMode.value;
      addTearDown(() => giftDegradationMode.value = oldMode);

      const dnkGift = GiftDef(
        code: 'dnk_universe',
        name: 'DNK Universe',
        diamonds: 2899,
        rarity: 'legendary',
        effect: 'video_dnk_universe',
      );

      // Mode 2: Mượt (60 FPS vector rotating rings + badge, 0 video decode)
      giftDegradationMode.value = GiftDegradationMode.reduced;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GiftEffectHost(
              events: controller.stream,
              clock: clock,
              muted: true,
              enableVideo: false,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();

      controller.add(
        makeEvent(id: 'dnk-reduced', gift: dnkGift, sender: senderA, startsAtMs: clock.nowMs - 20),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(PaintedGiftPlayer), findsOneWidget);

      // Flush fade-out before testing staticFallback
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      // Mode 3: Tĩnh (icon WebP + combo badge, 0 video decode)
      giftDegradationMode.value = GiftDegradationMode.staticFallback;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GiftEffectHost(
              events: controller.stream,
              clock: clock,
              muted: true,
              enableVideo: false,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();

      controller.add(
        makeEvent(id: 'dnk-static', gift: dnkGift, sender: senderB, startsAtMs: clock.nowMs - 20),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(PaintedGiftPlayer), findsNothing);
      expect(find.text('DNK Universe'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
