import '../data/models/history_entry.dart';

int totalHistoryTimeSecs(Iterable<HistoryEntry> entries) =>
    entries.fold(0, (total, entry) => total + entry.totalTimeSecs);

/// Distinct routines finished on [now]'s local calendar day.
int routinesDoneToday(Iterable<HistoryEntry> entries, DateTime now) => entries
    .where((entry) {
      final ended = entry.endedAt.toLocal();
      return ended.year == now.year &&
          ended.month == now.month &&
          ended.day == now.day;
    })
    .map((entry) => entry.routineId)
    .toSet()
    .length;

int currentDailyStreak(Iterable<HistoryEntry> entries, DateTime now) {
  final days = entries
      .map(
        (entry) => DateTime(
          entry.endedAt.year,
          entry.endedAt.month,
          entry.endedAt.day,
        ),
      )
      .toSet();
  if (days.isEmpty) return 0;

  final today = DateTime(now.year, now.month, now.day);
  var cursor = days.contains(today)
      ? today
      : today.subtract(const Duration(days: 1));
  var streak = 0;
  while (days.contains(cursor)) {
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
}
