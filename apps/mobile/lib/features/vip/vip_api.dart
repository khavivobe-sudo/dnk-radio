import '../../core/api/api_client.dart';
import 'vip_models.dart';

/// VIP endpoints live in the same gateway as everything else; this extension
/// keeps the large ApiClient surface tidy.
extension VipApi on ApiClient {
  Future<VipSnapshot> vipSnapshot() async {
    final json = await raw('GET', '/api/v1/vip/me');
    return VipSnapshot.fromJson(json);
  }

  Future<List<VipTier>> vipTiers() async {
    final json = await raw('GET', '/api/v1/vip/tiers');
    final rawTiers = json['tiers'];
    if (rawTiers is! List) return VipTier.fallback;
    return rawTiers
        .map((e) => VipTier.fromJson(e is Map ? e.map((k, v) => MapEntry('$k', v)) : const {}))
        .toList(growable: false);
  }

  Future<List<VipLeaderboardEntry>> vipLeaderboard({String period = 'all'}) async {
    final json = await raw('GET', '/api/v1/vip/leaderboard', query: {'period': period, 'limit': 50});
    final entries = json['entries'];
    if (entries is! List) return const [];
    return entries
        .map((e) => VipLeaderboardEntry.fromJson(e is Map ? e.map((k, v) => MapEntry('$k', v)) : const {}))
        .toList(growable: false);
  }
}
