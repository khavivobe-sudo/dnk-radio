/// VIPMeteorRibbon — luxury elongated rectangular golden petal & fairy-dust ribbon
/// sliding from the top for 12 s whenever a flagship VIP gift plays.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../live/widgets/petal_fairy_banner.dart';
import 'gift_config.dart';
import 'gift_coordinator.dart';
import 'vfx/vip_timeline.dart';

/// Same length as the VIP effect so the banner leaves together with it.
const int kVipRibbonMs = kVipDurationMs;

class VIPMeteorRibbon extends StatefulWidget {
  const VIPMeteorRibbon({
    super.key,
    required this.coordinator,
    this.durationMs = kVipRibbonMs,
    this.roomTitle,
  });

  final GiftCoordinator coordinator;
  final int durationMs;
  final String? roomTitle;

  @override
  State<VIPMeteorRibbon> createState() => _VIPMeteorRibbonState();
}

class _VIPMeteorRibbonState extends State<VIPMeteorRibbon> {
  VipRibbonData? _data;

  @override
  void initState() {
    super.initState();
    widget.coordinator.ribbon.addListener(_onRibbon);
    _onRibbon();
  }

  @override
  void didUpdateWidget(covariant VIPMeteorRibbon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coordinator != widget.coordinator) {
      oldWidget.coordinator.ribbon.removeListener(_onRibbon);
      widget.coordinator.ribbon.addListener(_onRibbon);
      _onRibbon();
    }
  }

  void _onRibbon() {
    final d = widget.coordinator.ribbon.value;
    if (d == null) {
      if (_data != null) setState(() => _data = null);
      return;
    }
    if (_data?.eventId == d.eventId) return;
    setState(() => _data = d);
  }

  @override
  void dispose() {
    widget.coordinator.ribbon.removeListener(_onRibbon);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    final effectiveRoomTitle = (widget.roomTitle ?? d.roomTitle)?.trim();
    return IgnorePointer(
      child: PetalFairyBanner(
        key: ValueKey('vip-meteor-ribbon-${d.eventId}'),
        item: GlobalBannerItem(
          id: d.eventId,
          kind: 'vip_gift',
          badgeLabel: 'SIÊU QUÀ VIP ĐỘC QUYỀN',
          senderName: d.senderName,
          senderVipTier: d.senderVipTier,
          receiverName: d.receiverName,
          roomId: d.roomId,
          roomTitle: (effectiveRoomTitle != null && effectiveRoomTitle.isNotEmpty)
              ? effectiveRoomTitle
              : null,
          message: d.text,
          durationMs: math.max(3000, d.durationMs),
          theme: PetalBannerTheme.celestialSakura,
        ),
        currentRoomId: d.roomId,
        onExpired: () => widget.coordinator.clearRibbon(),
      ),
    );
  }
}

/// Helper for tests: the exact ribbon sentence.
String vipRibbonText(String sender, String receiver) =>
    '🌟 $sender vừa thắp sáng bầu trời bằng Vũ Điệu Sao Băng tặng cho $receiver!';

bool ribbonFor(String giftId) => isVipGift(giftId);
