/// Optimistic gift sender: deducts the wallet immediately, rolls back on error.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/api_exception.dart';
import 'gift_models.dart';

class GiftSendRequest {
  const GiftSendRequest({
    required this.roomId,
    required this.receiverId,
    required this.giftId,
    required this.quantity,
    required this.clientRequestId,
  });

  final String roomId;
  final String receiverId;
  final String giftId;
  final int quantity;
  final String clientRequestId;
}

typedef GiftTransport = Future<GiftSendResponse> Function(GiftSendRequest req);

bool isInsufficientCoins(Object e) {
  if (e is ApiException) {
    return e.code == 'INSUFFICIENT_COINS' ||
        e.code == 'INSUFFICIENT_DIAMONDS' ||
        e.statusCode == 402;
  }
  return false;
}

class GiftSender {
  GiftSender({
    required this.transport,
    required this.roomId,
    int balance = 0,
    this.unlimited = false,
    this.requestTimeout = const Duration(seconds: 12),
    String Function()? idFactory,
  })  : balance = ValueNotifier<int>(balance),
        _idFactory = idFactory ?? _defaultId;

  final GiftTransport transport;
  final String roomId;
  final ValueNotifier<int> balance;
  bool unlimited;
  final Duration requestTimeout;
  final String Function() _idFactory;
  int _seq = 0;
  int _inflight = 0;
  bool _disposed = false;

  static String _defaultId() => 'g${DateTime.now().microsecondsSinceEpoch}';

  /// Unique per tap.
  String nextClientRequestId() => '${_idFactory()}-${_seq++}';

  void syncBalance(int value, {bool? unlimited}) {
    balance.value = value;
    if (unlimited != null) this.unlimited = unlimited;
  }

  /// Re-seeds from the auth wallet, but never while a send is in flight.
  void syncIfIdle(int? value, bool? unlimited) {
    if (_inflight > 0 || value == null) return;
    syncBalance(value, unlimited: unlimited);
  }

  Future<GiftSendOutcome> send({
    required GiftDto gift,
    required String receiverId,
    int quantity = 1,
  }) async {
    if (_disposed) {
      return const GiftSendOutcome(GiftSendStatus.failed, message: 'Phòng đã đóng.');
    }
    final cost = gift.price * quantity;
    if (!unlimited && cost > balance.value) {
      return const GiftSendOutcome(GiftSendStatus.insufficient);
    }
    final before = balance.value;
    _inflight++;
    if (!unlimited && !_disposed) balance.value = before - cost; // optimistic
    try {
      final res = await transport(GiftSendRequest(
        roomId: roomId,
        receiverId: receiverId,
        giftId: gift.id,
        quantity: quantity,
        clientRequestId: nextClientRequestId(),
      )).timeout(requestTimeout);
      _inflight--;
      // Trust the server balance only when no other tap is still in flight;
      // otherwise it would erase those taps' optimistic deductions (flicker/refund).
      if (!_disposed && !(res.unlimited || unlimited) && _inflight == 0) {
        balance.value = res.balance;
      }
      unlimited = res.unlimited || unlimited;
      return GiftSendOutcome(GiftSendStatus.ok, response: res);
    } on TimeoutException {
      _inflight--;
      if (!_disposed && !unlimited) balance.value = balance.value + cost;
      return const GiftSendOutcome(
        GiftSendStatus.failed,
        message: 'Mạng chậm — gửi quà hết thời gian chờ. Vui lòng thử lại.',
      );
    } catch (e) {
      _inflight--;
      // rollback exactly this tap's deduction (other in-flight taps keep theirs)
      if (!_disposed && !unlimited) balance.value = balance.value + cost;
      if (isInsufficientCoins(e)) {
        return GiftSendOutcome(GiftSendStatus.insufficient,
            message: e is ApiException ? e.friendly : null);
      }
      return GiftSendOutcome(GiftSendStatus.failed,
          message: e is ApiException ? e.friendly : '$e');
    }
  }

  void dispose() {
    _disposed = true;
    balance.dispose();
  }
}
