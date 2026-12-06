import 'dart:convert';

import '../data/models/history_entry.dart';
import '../features/runner/runner_models.dart';

int totalHistoryTimeSecs(Iterable<HistoryEntry> entries) =>
    entries.fold(0, (total, entry) => total + entry.totalTimeSecs);

/// Ids of routines finished on [day]'s local calendar day.
Set<String> routineIdsDoneOn(Iterable<HistoryEntry> entries, DateTime day) =>
    entries
        .where((entry) => isSameLocalDay(entry.endedAt, day))
        .map((entry) => entry.routineId)
        .toSet();

bool isSameLocalDay(DateTime a, DateTime day) {
  final l = a.toLocal();
  return l.year == day.year && l.month == day.month && l.day == day.day;
}

/// Distinct routines finished on [now]'s local calendar day.
int routinesDoneToday(Iterable<HistoryEntry> entries, DateTime now) =>
    routineIdsDoneOn(entries, now).length;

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

/// Seconds spent per local day for the [days] days ending on [now],
/// oldest first.
List<int> dailyTotalsSecs(
  Iterable<HistoryEntry> entries,
  DateTime now, {
  int days = 7,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final totals = List<int>.filled(days, 0);
  for (final entry in entries) {
    final ended = entry.endedAt.toLocal();
    final age = today
        .difference(DateTime(ended.year, ended.month, ended.day))
        .inDays;
    if (age >= 0 && age < days) totals[days - 1 - age] += entry.totalTimeSecs;
  }
  return totals;
}

Map<String, Object?> _detail(HistoryEntry entry) {
  final raw = entry.detailJson;
  if (raw == null) return const {};
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : const {};
  } on FormatException {
    return const {};
  }
}

/// Mood 1–5 logged after the run, or null.
int? historyMood(HistoryEntry entry) {
  final mood = _detail(entry)['mood'];
  return mood is int && mood >= 1 && mood <= 5 ? mood : null;
}

/// Per-step outcomes saved with the run; empty for older entries.
List<StepResult> historyStepResults(HistoryEntry entry) {
  final steps = _detail(entry)['steps'];
  if (steps is! List) return const [];
  final results = <StepResult>[];
  for (final raw in steps) {
    try {
      results.add(StepResult.fromJson((raw as Map).cast<String, Object?>()));
    } catch (_) {
      // Skip a malformed record rather than hiding the whole run.
    }
  }
  return results;
}
