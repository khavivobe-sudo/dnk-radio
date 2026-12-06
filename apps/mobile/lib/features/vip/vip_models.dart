import 'package:flutter/material.dart';

import '../../core/models/models.dart';

int _i(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

Map<String, dynamic> _map(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};

Color _hexColor(String? value, Color fallback) {
  final raw = (value ?? '').replaceFirst('#', '');
  if (raw.length != 6) return fallback;
  final parsed = int.tryParse(raw, radix: 16);
  return parsed == null ? fallback : Color(0xFF000000 | parsed);
}

/// A VIP tier issued by `GET /api/v1/vip/tiers` (`v8.0.0` — 10 tiers, no public price ladder).
class VipTier {
  const VipTier({
    required this.level,
    required this.code,
    required this.name,
    required this.color,
    this.accentColor = const Color(0xFFFFF3B0),
    this.perk = '',
    this.discountPct = 0,
  });

  final int level;
  final String code;
  final String name;
  final Color color;
  final Color accentColor;
  final String perk;
  final int discountPct;

  factory VipTier.fromJson(Map<String, dynamic> j) {
    final lvl = _i(j['level']);
    final fallbackTier = VipStyles.of(lvl);
    return VipTier(
      level: lvl,
      code: '${j['code'] ?? fallbackTier.code}',
      name: '${j['name'] ?? fallbackTier.name}',
      color: _hexColor('${j['color'] ?? ''}', fallbackTier.color),
      accentColor: _hexColor('${j['accentColor'] ?? ''}', fallbackTier.accentColor),
      perk: '${j['perk'] ?? fallbackTier.perk}',
      discountPct: _i(j['discountPct']),
    );
  }

  /// 10 distinct luminous signature palettes for VIP 1..10 (thresholds kept strictly server-side).
  static const List<VipTier> fallback = [
    VipTier(
      level: 0,
      code: 'member',
      name: 'Thành viên',
      color: Color(0xFF8A8F98),
      accentColor: Color(0xFFB4B9C2),
      perk: 'Tham gia toàn bộ phòng Live Radio công khai',
    ),
    VipTier(
      level: 1,
      code: 'vip1',
      name: 'VIP 1',
      color: Color(0xFF34D399),
      accentColor: Color(0xFFA7F3D0),
      perk: 'Huy hiệu Bó Hoa Ngọc Bích óng ánh khi bình luận Live Radio',
    ),
    VipTier(
      level: 2,
      code: 'vip2',
      name: 'VIP 2',
      color: Color(0xFF38BDF8),
      accentColor: Color(0xFFBAE6FD),
      perk: 'Huy hiệu Bó Hoa Thanh Lam phát sáng khi bình luận Live Radio',
    ),
    VipTier(
      level: 3,
      code: 'vip3',
      name: 'VIP 3',
      color: Color(0xFF818CF8),
      accentColor: Color(0xFFC7D2FE),
      perk: 'Huy hiệu Bó Hoa Bạch Nguyệt tím biếc nổi bật trong phòng Live',
    ),
    VipTier(
      level: 4,
      code: 'vip4',
      name: 'VIP 4',
      color: Color(0xFFF472B6),
      accentColor: Color(0xFFFBCFE8),
      perk: 'Huy hiệu Bó Hoa Hồng Liên lấp lánh ưu tiên hiển thị chat Live',
    ),
    VipTier(
      level: 5,
      code: 'vip5',
      name: 'VIP 5',
      color: Color(0xFFFACC15),
      accentColor: Color(0xFFFEF08A),
      perk: 'Huy hiệu Bó Hoa Hoàng Kim ánh vàng rực rỡ khi bình luận Live',
    ),
    VipTier(
      level: 6,
      code: 'vip6',
      name: 'VIP 6',
      color: Color(0xFFFB923C),
      accentColor: Color(0xFFFED7AA),
      perk: 'Huy hiệu Bó Hoa Hổ Phách rực sáng + hào quang vào phòng Live',
    ),
    VipTier(
      level: 7,
      code: 'vip7',
      name: 'VIP 7',
      color: Color(0xFFF87171),
      accentColor: Color(0xFFFECACA),
      perk: 'Huy hiệu Bó Hoa Chu Tước đỏ thẫm óng ánh toàn phòng Live',
    ),
    VipTier(
      level: 8,
      code: 'vip8',
      name: 'VIP 8',
      color: Color(0xFFE879F9),
      accentColor: Color(0xFFF5D0FE),
      perk: 'Huy hiệu Bó Hoa Phượng Hoàng rực rỡ + ưu tiên nổi bật',
    ),
    VipTier(
      level: 9,
      code: 'vip9',
      name: 'VIP 9',
      color: Color(0xFF2DD4BF),
      accentColor: Color(0xFF99F6E4),
      perk: 'Huy hiệu Bó Hoa Tử Vi Đế hào quang ngọc lục bảo sang trọng',
    ),
    VipTier(
      level: 10,
      code: 'vip10',
      name: 'VIP 10',
      color: Color(0xFFFFD700),
      accentColor: Color(0xFFFFF3B0),
      perk: 'Huy hiệu Bó Hoa Chí Tôn Hoàng Đế đỉnh cao óng ánh nhất DNK Radio',
    ),
  ];
}

/// Static tier styling used by badges that should not block on a network call.
abstract final class VipStyles {
  static VipTier of(int level) {
    if (level <= 0) return VipTier.fallback.first;
    for (final tier in VipTier.fallback) {
      if (tier.level == level) return tier;
    }
    return VipTier.fallback.last;
  }

  static Color colorOf(int level) => of(level).color;
  static Color accentOf(int level) => of(level).accentColor;
  static String nameOf(int level) => of(level).name;
}

class VipProfile {
  const VipProfile({
    this.points = 0,
    this.rechargedDiamonds = 0,
    this.tier = const VipTier(
      level: 0,
      code: 'member',
      name: 'Thành viên',
      color: Color(0xFF8A8F98),
      accentColor: Color(0xFFB4B9C2),
    ),
    this.nextTier,
    this.progressPct = 0,
    this.discountPct = 0,
    this.lifetimeSpent = 0,
  });

  final int points;
  final int rechargedDiamonds;
  final VipTier tier;
  final VipTier? nextTier;
  final double progressPct;
  final int discountPct;
  final int lifetimeSpent;

  factory VipProfile.fromJson(Map<String, dynamic> j) {
    final recharged = _i(j['rechargedDiamonds'], _i(j['points']));
    return VipProfile(
      points: _i(j['points'], recharged),
      rechargedDiamonds: recharged,
      tier: VipTier.fromJson(_map(j['tier'])),
      nextTier: j['nextTier'] == null ? null : VipTier.fromJson(_map(j['nextTier'])),
      progressPct: (j['progressPct'] as num?)?.toDouble() ?? 0,
      discountPct: _i(j['discountPct']),
      lifetimeSpent: _i(j['lifetimeSpent']),
    );
  }
}

class VipHistoryEntry {
  const VipHistoryEntry({
    required this.id,
    required this.pointsBefore,
    required this.pointsAfter,
    required this.tierBefore,
    required this.tierAfter,
    required this.reason,
    this.createdAt,
  });

  final String id;
  final int pointsBefore;
  final int pointsAfter;
  final int tierBefore;
  final int tierAfter;
  final String reason;
  final DateTime? createdAt;

  factory VipHistoryEntry.fromJson(Map<String, dynamic> j) => VipHistoryEntry(
        id: '${j['id'] ?? ''}',
        pointsBefore: _i(j['pointsBefore']),
        pointsAfter: _i(j['pointsAfter']),
        tierBefore: _i(j['tierBefore']),
        tierAfter: _i(j['tierAfter']),
        reason: '${j['reason'] ?? ''}',
        createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}')?.toLocal(),
      );
}

class VipSnapshot {
  const VipSnapshot({required this.profile, required this.tiers, required this.history});

  final VipProfile profile;
  final List<VipTier> tiers;
  final List<VipHistoryEntry> history;

  factory VipSnapshot.fromJson(Map<String, dynamic> j) => VipSnapshot(
        profile: VipProfile.fromJson(_map(j['profile'])),
        tiers: (j['tiers'] is List)
            ? (j['tiers'] as List).map((e) => VipTier.fromJson(_map(e))).toList(growable: false)
            : VipTier.fallback,
        history: (j['history'] is List)
            ? (j['history'] as List).map((e) => VipHistoryEntry.fromJson(_map(e))).toList(growable: false)
            : const [],
      );
}

class VipLeaderboardEntry {
  const VipLeaderboardEntry({required this.rank, required this.user, required this.points});

  final int rank;
  final User user;
  final int points;

  factory VipLeaderboardEntry.fromJson(Map<String, dynamic> j) => VipLeaderboardEntry(
        rank: _i(j['rank']),
        user: User.fromJson(_map(j['user'])),
        points: _i(j['points']),
      );
}
