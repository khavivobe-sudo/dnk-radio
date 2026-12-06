import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/vip/vip_badge.dart';
import 'package:dnk_radio/features/vip/vip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('VipTier.fallback exposes 10 distinct luminous VIP colors with 0% discount', () {
    expect(VipTier.fallback.length, 11); // Member (0) + VIP 1..10
    final colors = <Color>{};
    for (var lvl = 1; lvl <= 10; lvl++) {
      final tier = VipStyles.of(lvl);
      expect(tier.level, lvl);
      expect(tier.discountPct, 0);
      colors.add(tier.color);
    }
    expect(colors.length, 10, reason: 'Every VIP tier 1..10 must have a distinct signature color');
  });

  testWidgets('VipChatBadge renders iridescent bouquet badge for all 10 VIP tiers cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var lvl = 1; lvl <= 10; lvl++) VipChatBadge(level: lvl),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('VIP 1'), findsOneWidget);
    expect(find.text('VIP 5'), findsOneWidget);
    expect(find.text('VIP 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Post & WalletInfo parse v8.0 bouquet tip & buyback/VIP fields cleanly', () {
    final post = Post.fromJson({
      'id': 'p-1',
      'author': {'id': 'u-1', 'username': 'dj', 'displayName': 'DJ'},
      'content': 'Xin chào',
      'bouquetCount': 7,
      'viewerSentBouquet': true,
    });
    expect(post.bouquetCount, 7);
    expect(post.viewerSentBouquet, true);

    final wallet = WalletInfo.fromJson({
      'diamonds': 250,
      'vipTier': 4,
      'vipRechargedDiamonds': 200,
      'buybackFeePct': 30,
      'minCashoutDiamonds': 50,
      'legalDisclaimer': 'Không cá cược',
    });
    expect(wallet.diamonds, 250);
    expect(wallet.vipTier, 4);
    expect(wallet.vipRechargedDiamonds, 200);
    expect(wallet.buybackFeePct, 30);
    expect(wallet.legalDisclaimer, 'Không cá cược');
  });
}
