import 'package:flutter_test/flutter_test.dart';
import 'dart:async';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/gift_sender.dart';
import 'package:dnk_radio/features/gift/gift_density_governor.dart';
import 'package:dnk_radio/features/gift/gift_effect_queue.dart';

GiftVfxItem _i(String id, int p) => GiftVfxItem(
    eventId: id, giftId: 'gift_flower', priority: p, durationMs: 100, renderType: 'x');

void main() {
  test('governor drops on slow frames and recovers', () {
    final g = GiftDensityGovernor();
    for (var i = 0; i < 20; i++) {
      g.report(30);
    }
    expect(g.density, closeTo(0.35, 1e-9));
    expect(g.scale(100), 35);
    for (var i = 0; i < 1000; i++) {
      g.report(8);
    }
    expect(g.density, 1.0);
    expect(g.scale(0), 0);
  });

  test('queue is idempotent and bounded', () {
    final q = PriorityVFXQueueManager(maxQueueLength: 3);
    expect(q.enqueue(_i('a', 1)), isTrue);
    expect(q.enqueue(_i('a', 1)), isFalse);
    for (var i = 0; i < 10; i++) {
      q.enqueue(_i('e$i', 1));
    }
    expect(q.length, lessThanOrEqualTo(3));
    q.completeCurrent();
    expect(q.enqueue(_i('a', 1)), isFalse);
  });

  test('concurrent sends: server balance never erases other in-flight deductions', () async {
    final c1 = Completer<GiftSendResponse>(), c2 = Completer<GiftSendResponse>();
    var n = 0;
    final s = GiftSender(
        transport: (r) => (n++ == 0 ? c1 : c2).future, roomId: 'r', balance: 100);
    final f1 = s.send(gift: giftById(kGiftBicycle)!, receiverId: 'x');
    final f2 = s.send(gift: giftById(kGiftBicycle)!, receiverId: 'x');
    expect(s.balance.value, 80);
    c1.complete(const GiftSendResponse(balance: 90));
    await f1;
    expect(s.balance.value, 80); // second tap still in flight
    c2.complete(const GiftSendResponse(balance: 80));
    await f2;
    expect(s.balance.value, 80);
  });

  test('failed send rolls back only its own deduction', () async {
    final s = GiftSender(
        transport: (r) async => throw StateError('net'), roomId: 'r', balance: 50);
    final out = await s.send(gift: giftById(kGiftBicycle)!, receiverId: 'x');
    expect(out.ok, isFalse);
    expect(s.balance.value, 50);
  });}
