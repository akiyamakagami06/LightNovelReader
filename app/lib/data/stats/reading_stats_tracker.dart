import 'dart:convert';

import '../db/app_database.dart';

/// Tracks daily reading minutes in SQLite `app_settings` (`stats.dailyMinutes`)
/// and computes summary metrics for the in-app stats cards (Today, Weekly
/// heatmap, Monthly calendar, and consecutive reading streak).
class ReadingStatsTracker {
  ReadingStatsTracker._();

  static const String _key = 'stats.dailyMinutes';

  static String dateKey(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  static Future<Map<String, int>> loadDailyMinutes(AppDatabase db) async {
    final raw = await db.getSetting(_key);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      final out = <String, int>{};
      decoded.forEach((k, v) {
        if (k is String && v is num && v > 0) {
          out[k] = v.toInt();
        }
      });
      return out;
    } catch (_) {
      return <String, int>{};
    }
  }

  static Future<void> recordMinutes(
    AppDatabase db,
    int minutes, {
    DateTime? now,
  }) async {
    if (minutes <= 0) return;
    final map = await loadDailyMinutes(db);
    final key = dateKey(now ?? DateTime.now());
    map[key] = (map[key] ?? 0) + minutes;
    await db.setSetting(_key, jsonEncode(map));
  }

  static int todayMinutes(Map<String, int> map, {DateTime? now}) {
    return map[dateKey(now ?? DateTime.now())] ?? 0;
  }

  /// Returns 7 integers for Monday..Sunday of the week containing [now].
  static List<int> currentWeekMinutes(Map<String, int> map, {DateTime? now}) {
    final ref = (now ?? DateTime.now()).toLocal();
    final monday = DateTime(ref.year, ref.month, ref.day)
        .subtract(Duration(days: ref.weekday - 1));
    return [
      for (var i = 0; i < 7; i++)
        map[dateKey(monday.add(Duration(days: i)))] ?? 0,
    ];
  }

  /// Counts consecutive reading days ending today (or yesterday if today is 0).
  static int consecutiveDays(Map<String, int> map, {DateTime? now}) {
    final ref = (now ?? DateTime.now()).toLocal();
    var cursor = DateTime(ref.year, ref.month, ref.day);
    if ((map[dateKey(cursor)] ?? 0) <= 0) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var streak = 0;
    while ((map[dateKey(cursor)] ?? 0) > 0) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }
}
