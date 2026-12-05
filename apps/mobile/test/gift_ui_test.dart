import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/gift/combo_ring_button.dart';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/gift/gift_coordinator.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/gift_sender.dart';
import 'package:dnk_radio/features/gift/luxury_gift_drawer.dart';
import 'package:dnk_radio/features/gift/tiktok_combo_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = const Size(780, 1700);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  const targets = [
    GiftTarget(id: 'host', name: 'DJ Host', isHost: true, initials: 'DH'),
    GiftTarget(id: 'g1', name: 'Khách 1', initials: 'K1'),
  ];

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: Stack(children: [child])));

  testWidgets('drawer renders exactly 5 gifts with a fake API', (tester) async {
    phone(tester);
    final balance = ValueNotifier<int>(500);
    final sender = GiftSender(
      roomId: 'r',
      balance: 500,
      transport: (r) async => const GiftSendResponse(balance: 499),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SingleChildScrollView(
            child: LuxuryGiftDrawer(
              gifts: const [], // even an empty/legacy catalog shows the 5
              targets: targets,
              balance: sender.balance,
              onSend: (g, t) => sender.send(gift: g, receiverId: t.id),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GiftTile), findsNWidgets(5));
    expect(find.text('VIP'), findsOneWidget);
    expect(find.text('Tặng Host'), findsOneWidget);
    expect(find.text('Vũ Điệu Sao Băng (VIP)'), findsOneWidget);
    balance.dispose();

    // tap "Tặng" => becomes the combo ring with COMBO x1
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('COMBO'), findsOneWidget);
    expect(find.text('x1'), findsOneWidget);
    expect(sender.balance.value, 499);
    // remove the tree so the 3.5 s ring timer is disposed
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('INSUFFICIENT_COINS opens the top-up prompt', (tester) async {
    phone(tester);
    final sender = GiftSender(
      roomId: 'r',
      balance: 0,
      transport: (r) async => const GiftSendResponse(balance: 0),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: targets,
            balance: sender.balance,
            onSend: (g, t) => sender.send(gift: g, receiverId: t.id),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Số dư xu chưa đủ'), findsOneWidget);
    expect(sender.balance.value, 0);
    await tester.tap(find.text('Để sau'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('banner stack never shows more than 2 pills', (tester) async {
    final c = GiftCoordinator();
    await tester.pumpWidget(host(TikTokComboBanner(coordinator: c)));
    for (var i = 0; i < 4; i++) {
      c.ingest(GiftEvent(
        eventId: 'e$i',
        roomId: 'room',
        gift: giftById(kGiftBicycle)!,
        sender: User(id: 's$i', username: 's$i', displayName: 'S$i'),
        receiver: const User(id: 'r', username: 'r', displayName: 'R'),
        startsAtMs: 0,
      ));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ComboPill), findsNWidgets(2));
    expect(c.slots.value.length, 2);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('ComboRingButton counts taps and refills', (tester) async {
    var sent = 0;
    await tester.pumpWidget(host(Center(
      child: ComboRingButton(onSend: () async {
        sent++;
        return true;
      }),
    )));
    await tester.tap(find.byType(ComboRingButton));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(ComboRingButton));
    await tester.pump(const Duration(milliseconds: 50));
    expect(sent, 2);
    expect(find.text('x2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3600));
    expect(find.text('Tặng'), findsOneWidget); // ring ran out
  });

  testWidgets('drawer excludes self target and disables send when alone', (tester) async {
    phone(tester);
    var called = 0;
    final balance = ValueNotifier<int>(500);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: const [
              GiftTarget(id: 'me', name: 'Host', isHost: true, initials: 'HO'),
            ],
            excludeUserId: 'me',
            balance: balance,
            onSend: (g, t) async {
              called++;
              return const GiftSendOutcome(GiftSendStatus.ok);
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('gift-no-target-hint')), findsOneWidget);
    expect(find.text('Chưa có ai khác trên ghế để nhận quà'), findsOneWidget);
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(called, 0);
    await tester.pumpWidget(const SizedBox());
    balance.dispose();
  });

  testWidgets('drawer shows visible inline error banner on failed send', (tester) async {
    phone(tester);
    final balance = ValueNotifier<int>(500);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: targets,
            balance: balance,
            onSend: (g, t) async => const GiftSendOutcome(
              GiftSendStatus.failed,
              message: 'Không thể tự tặng quà cho chính mình',
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('gift-drawer-error')), findsOneWidget);
    expect(find.text('Không thể tự tặng quà cho chính mình'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpWidget(const SizedBox());
    balance.dispose();
  });

  testWidgets('solo room with onShowcase enables combo preview and auto-closes VIP VFX', (tester) async {
    phone(tester);
    final balance = ValueNotifier<int>(500);
    final showcased = <String>[];
    var closed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: const [],
            balance: balance,
            onSend: (g, t) async => const GiftSendOutcome(GiftSendStatus.ok),
            onShowcase: (g) => showcased.add(g.code),
            onClose: () => closed++,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('gift-preview-btn')), findsOneWidget);

    // 1. Default selected gift is Bông Hoa (COMBO_TOAST) -> stays open for rapid combo!
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byType(ComboRingButton));
    await tester.pump(const Duration(milliseconds: 60));
    expect(showcased, [kGiftFlower, kGiftFlower]);
    expect(closed, 0);

    // 2. Select Vũ Điệu Sao Băng (VIP) -> tapping Tặng showcases & auto-closes drawer!
    await tester.tap(find.byKey(const ValueKey('gift-tile-gift_campfire_meteor_vip')));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(showcased.last, 'gift_campfire_meteor_vip');
    expect(closed, 1);

    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpWidget(const SizedBox());
    balance.dispose();
  });
}
