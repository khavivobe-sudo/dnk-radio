import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local, real “streak” for the profile garden: consecutive calendar days the
/// account opened the app. Nothing is invented — a brand-new account starts at
/// zero and the garden path stays unlit until the first visit is recorded.
abstract final class StreakStore {
  static const String _countKey = 'dnk.garden.streak';
  static const String _dayKey = 'dnk.garden.streak_day';

  /// Current streak in days (0 when today has not been visited yet or the chain
  /// was broken).
  static Future<int> load() async {
    final prefs = await SharedPreferences.getInstance();
    final days = prefs.getInt(_countKey) ?? 0;
    final lastDay = prefs.getString(_dayKey);
    if (lastDay == null) return 0;
    final difference = _daysBetween(lastDay, _todayKey);
    if (difference == 0 || difference == 1) return days;
    return 0;
  }

  /// Records today's visit and returns the resulting streak.
  static Future<int> touchToday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey;
    final lastDay = prefs.getString(_dayKey);
    if (lastDay == today) {
      return prefs.getInt(_countKey) ?? 0;
    }
    final difference = lastDay == null ? 0 : _daysBetween(lastDay, today);
    final previous = prefs.getInt(_countKey) ?? 0;
    final next = (difference == 0 || difference == 1) ? previous + 1 : 1;
    await prefs.setString(_dayKey, today);
    await prefs.setInt(_countKey, next);
    return next;
  }

  static String get _todayKey {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  static int _daysBetween(String from, String to) {
    final a = DateTime.tryParse(from);
    final b = DateTime.tryParse(to);
    if (a == null || b == null) return -1;
    return b.difference(a).inDays;
  }
}

/// Small helper for tests/QA: expose the streak semantics without IO.
@visibleForTesting
int streakNextValue({required int previous, required int daysSincePrevious}) {
  if (daysSincePrevious == 0) return previous;
  if (daysSincePrevious == 1) return previous + 1;
  return 1;
}
