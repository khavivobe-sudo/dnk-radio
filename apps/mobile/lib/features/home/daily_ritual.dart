import 'package:shared_preferences/shared_preferences.dart';

/// Persisted state of the daily “thắp đèn” ritual.
class DailyStreak {
  const DailyStreak({required this.streak, required this.litToday});

  const DailyStreak.cold() : streak = 0, litToday = false;

  final int streak;
  final bool litToday;
}

/// Tiny SharedPreferences-backed ritual store owned by the Home feature.
abstract final class DailyRitual {
  static const String _lastKey = 'dnk.home.last_lit';
  static const String _streakKey = 'dnk.home.streak';

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static Future<DailyStreak> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastKey);
      final last = raw == null ? null : DateTime.tryParse(raw);
      final streak = prefs.getInt(_streakKey) ?? 0;
      final litToday = last != null && _sameDay(last, DateTime.now());
      return DailyStreak(streak: streak, litToday: litToday);
    } catch (_) {
      return const DailyStreak.cold();
    }
  }

  /// Lights the lamp for today. The streak grows only when yesterday was also
  /// lit; otherwise it restarts at 1. Never throws.
  static Future<DailyStreak> lightToday() async {
    final now = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastKey);
      final last = raw == null ? null : DateTime.tryParse(raw);
      final previous = prefs.getInt(_streakKey) ?? 0;
      int next;
      if (last != null && _sameDay(last, now)) {
        next = previous;
      } else if (last != null &&
          _sameDay(last.add(const Duration(days: 1)), now)) {
        next = previous + 1;
      } else {
        next = 1;
      }
      await prefs.setString(_lastKey, _dayKey(now));
      await prefs.setInt(_streakKey, next);
      return DailyStreak(streak: next, litToday: true);
    } catch (_) {
      return const DailyStreak(streak: 1, litToday: true);
    }
  }
}
