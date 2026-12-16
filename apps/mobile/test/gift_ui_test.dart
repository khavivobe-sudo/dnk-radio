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

  testWidgets('drawer renders 20 gifts with tier tabs and a fake API', (tester) async {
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
              gifts: const [], // even an empty/legacy catalog shows the 20
              targets: targets,
              balance: sender.balance,
              onSend: (g, t) => sender.send(gift: g, receiverId: t.id),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('gift-tier-tab-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('gift-tier-tab-4')), findsOneWidget);
    expect(find.text('Mãi Mãi Bên Nhau'), findsOneWidget);
    expect(find.text('Tặng Host'), findsOneWidget);
    // Switch to VIP tier tab (4) and verify all 3 VIP gifts are visible
    await tester.tap(find.byKey(const ValueKey('gift-tier-tab-4')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Vũ Điệu Sao Băng (VIP)'), findsOneWidget);
    expect(find.text('Hôn Lễ Ngân Hà'), findsOneWidget);
    expect(find.text('Bản Giao Hưởng Cực Quang 1314'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('gift-tier-tab-0')));
    await tester.pump(const Duration(milliseconds: 100));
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

  testWidgets('solo room removes Xem thử preview button and strictly disables sending alone', (tester) async {
    phone(tester);
    final balance = ValueNotifier<int>(500);
    var sent = 0;
    var closed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: const [],
            balance: balance,
            onSend: (g, t) async {
              sent++;
              return const GiftSendOutcome(GiftSendStatus.ok);
            },
            onClose: () => closed++,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('gift-preview-btn')), findsNothing);
    expect(find.text('Xem thử'), findsNothing);
    expect(find.byKey(const ValueKey('gift-no-target-hint')), findsOneWidget);
    expect(find.text('Chưa có ai khác trên ghế để nhận quà'), findsOneWidget);

    // Selecting VIP or Flower while alone must never send or self-trigger VFX.
    await tester.tap(find.byKey(const ValueKey('gift-tier-tab-4')));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.byKey(const ValueKey('gift-tile-gift_campfire_meteor_vip')));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(sent, 0);
    expect(closed, 0);

    await tester.pumpWidget(const SizedBox());
    balance.dispose();
  });

  testWidgets('switching tier tabs auto-selects visible gift when previous gift is in another tier', (tester) async {
    phone(tester);
    final sentCodes = <String>[];
    final balance = ValueNotifier<int>(1000);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LuxuryGiftDrawer(
            gifts: const [],
            targets: targets,
            balance: balance,
            onSend: (g, t) async {
              sentCodes.add(g.code);
              return const GiftSendOutcome(GiftSendStatus.ok);
            },
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 80));
    // Initially gift_flower (Tier 1) is selected. Switch to Tier 3 -> must auto-select a Tier 3 gift!
    await tester.tap(find.byKey(const ValueKey('gift-tier-tab-3')));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Tặng'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(sentCodes, isNotEmpty);
    expect(giftTierOf(sentCodes.single), 3);
    await tester.pumpWidget(const SizedBox());
    balance.dispose();
  });
}
