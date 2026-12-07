/// Gift DTO + send response (v7.3 contract). `GiftDto` is the shared [GiftDef].
library;

import '../../core/models/models.dart';

export '../../core/models/models.dart' show GiftDef, GiftEvent;

typedef GiftDto = GiftDef;

/// A destination for a gift: the host or a seated guest.
class GiftTarget {
  const GiftTarget({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.initials = '?',
    this.isHost = false,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final String initials;
  final bool isHost;
}

/// Parsed `POST /api/v1/gifts/send` response.
class GiftSendResponse {
  const GiftSendResponse({
    required this.balance,
    this.unlimited = false,
    this.comboKey,
    this.comboCount,
    this.event,
    this.transactionId,
  });

  final int balance;
  final bool unlimited;
  final String? comboKey;
  final int? comboCount;
  final Map<String, dynamic>? event;
  final String? transactionId;

  factory GiftSendResponse.fromJson(Map<String, dynamic> r) {
    final ev = r['event'];
    final rawBalance = r['balance'];
    final safeBalance =
        (rawBalance is num && rawBalance.isFinite) ? rawBalance.toInt() : 0;
    final rawCombo = r['comboCount'];
    final safeCombo =
        (rawCombo is num && rawCombo.isFinite) ? rawCombo.toInt() : null;
    return GiftSendResponse(
      balance: safeBalance,
      unlimited: r['unlimited'] == true,
      comboKey: r['comboKey']?.toString(),
      comboCount: safeCombo,
      event: ev is Map ? ev.map((k, v) => MapEntry('$k', v)) : null,
      transactionId: r['transactionId']?.toString(),
    );
  }
}

/// Outcome of one optimistic send tap.
enum GiftSendStatus { ok, insufficient, failed }

class GiftSendOutcome {
  const GiftSendOutcome(this.status, {this.message, this.response});
  final GiftSendStatus status;
  final String? message;
  final GiftSendResponse? response;
  bool get ok => status == GiftSendStatus.ok;
}
