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

/// A VIP tier exactly as issued by `GET /api/v1/vip/tiers`.
class VipTier {
  const VipTier({
    required this.level,
    required this.code,
    required this.name,
    required this.minPoints,
    required this.discountPct,
    required this.color,
    required this.perk,
  });

  final int level;
  final String code;
  final String name;
  final int minPoints;
  final int discountPct;
  final Color color;
  final String perk;

  factory VipTier.fromJson(Map<String, dynamic> j) => VipTier(
        level: _i(j['level']),
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        minPoints: _i(j['minPoints']),
        discountPct: _i(j['discountPct']),
        color: _hexColor('${j['color'] ?? ''}', const Color(0xFFD4A24C)),
        perk: '${j['perk'] ?? ''}',
      );

  static const List<VipTier> fallback = [
    VipTier(level: 0, code: 'member', name: 'Thành viên', minPoints: 0, discountPct: 0, color: Color(0xFF8A8F98), perk: 'Mở khoá toàn bộ phòng công khai'),
    VipTier(level: 1, code: 'bronze', name: 'Đồng', minPoints: 5000, discountPct: 2, color: Color(0xFFC77B4A), perk: 'Giảm 2% giá quà'),
    VipTier(level: 2, code: 'silver', name: 'Bạc', minPoints: 20000, discountPct: 4, color: Color(0xFFB9C2CF), perk: 'Giảm 4% giá quà'),
    VipTier(level: 3, code: 'gold', name: 'Vàng', minPoints: 60000, discountPct: 6, color: Color(0xFFE0B355), perk: 'Giảm 6% giá quà'),
    VipTier(level: 4, code: 'platinum', name: 'Bạch Kim', minPoints: 150000, discountPct: 8, color: Color(0xFF7FE3D4), perk: 'Giảm 8% giá quà'),
    VipTier(level: 5, code: 'diamond', name: 'Kim Cương', minPoints: 400000, discountPct: 10, color: Color(0xFF7FB2FF), perk: 'Giảm 10% giá quà'),
    VipTier(level: 6, code: 'legend', name: 'Huyền Thoại', minPoints: 1000000, discountPct: 12, color: Color(0xFFFF6FAE), perk: 'Giảm 12% giá quà'),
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
  static String nameOf(int level) => of(level).name;
}

class VipProfile {
  const VipProfile({
    this.points = 0,
    this.tier = const VipTier(level: 0, code: 'member', name: 'Thành viên', minPoints: 0, discountPct: 0, color: Color(0xFF8A8F98), perk: ''),
    this.nextTier,
    this.pointsToNext = 0,
    this.progressPct = 0,
    this.discountPct = 0,
    this.lifetimeSpent = 0,
  });

  final int points;
  final VipTier tier;
  final VipTier? nextTier;
  final int pointsToNext;
  final double progressPct;
  final int discountPct;
  final int lifetimeSpent;

  factory VipProfile.fromJson(Map<String, dynamic> j) => VipProfile(
        points: _i(j['points']),
        tier: VipTier.fromJson(_map(j['tier'])),
        nextTier: j['nextTier'] == null ? null : VipTier.fromJson(_map(j['nextTier'])),
        pointsToNext: _i(j['pointsToNext']),
        progressPct: (j['progressPct'] as num?)?.toDouble() ?? 0,
        discountPct: _i(j['discountPct']),
        lifetimeSpent: _i(j['lifetimeSpent']),
      );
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
