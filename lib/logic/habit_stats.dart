import '../models.dart';

class HabitStats {
  const HabitStats({
    required this.currentStreak,
    required this.bestStreak,
    required this.rate30,
    required this.totalDone,
  });
  final int currentStreak;
  final int bestStreak;

  /// Share of due days in the last 30 days that were completed (0..1).
  final double rate30;
  final int totalDone;
}

/// Streaks count consecutive *due* days that hit the target; days the habit is
/// not scheduled are skipped rather than breaking the streak. Today only
/// counts once it is done, so an unfinished today does not reset the streak.
HabitStats computeStats(Habit h, Map<int, int> log, DateTime today) {
  today = dateOnly(today);
  final created = dateOnly(h.createdAt);
  bool done(DateTime d) => (log[dayKey(d)] ?? 0) >= h.targetPerDay;

  final firstLogged = log.keys.isEmpty ? null : fromDayKey(log.keys.reduce((a, b) => a < b ? a : b));
  var start = created;
  if (firstLogged != null && firstLogged.isBefore(start)) start = firstLogged;

  var best = 0, run = 0, total = 0;
  for (var d = start; !d.isAfter(today); d = _next(d)) {
    if (!h.isDueOn(d)) continue;
    if (done(d)) {
      run++;
      total++;
      if (run > best) best = run;
    } else if (d != today) {
      run = 0;
    }
  }

  var current = 0;
  for (var d = today; !d.isBefore(start); d = _prev(d)) {
    if (!h.isDueOn(d)) continue;
    if (done(d)) {
      current++;
    } else if (d != today) {
      break;
    }
  }

  var due = 0, hit = 0;
  for (var i = 0; i < 30; i++) {
    final d = DateTime(today.year, today.month, today.day - i);
    if (d.isBefore(start)) break;
    if (!h.isDueOn(d)) continue;
    if (d == today && !done(d)) continue;
    due++;
    if (done(d)) hit++;
  }

  return HabitStats(
    currentStreak: current,
    bestStreak: best,
    rate30: due == 0 ? 0 : hit / due,
    totalDone: total,
  );
}

DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);
DateTime _prev(DateTime d) => DateTime(d.year, d.month, d.day - 1);
