import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/services/history_stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('currentDailyStreak counts consecutive recent completion days', () {
    final entries = [
      _entry('today', DateTime(2026, 1, 5), 60),
      _entry('yesterday', DateTime(2026, 1, 4), 120),
      _entry('gap', DateTime(2026, 1, 2), 180),
    ];

    expect(currentDailyStreak(entries, DateTime(2026, 1, 5, 12)), 2);
  });

  test('totalHistoryTimeSecs sums completed session time', () {
    final entries = [
      _entry('a', DateTime(2026, 1, 5), 60),
      _entry('b', DateTime(2026, 1, 6), 120),
    ];

    expect(totalHistoryTimeSecs(entries), 180);
  });

  test('routinesDoneToday counts distinct routines finished today only', () {
    final entries = [
      _entry('a', DateTime(2026, 1, 5, 7), 60, routineId: 'morning'),
      _entry('b', DateTime(2026, 1, 5, 23, 59), 60, routineId: 'morning'),
      _entry('c', DateTime(2026, 1, 5, 9), 60, routineId: 'evening'),
      _entry('d', DateTime(2026, 1, 4, 23, 59), 60, routineId: 'focus'),
    ];

    expect(routinesDoneToday(entries, DateTime(2026, 1, 5, 12)), 2);
    expect(routinesDoneToday(entries, DateTime(2026, 1, 6)), 0);
  });

  test('dailyTotalsSecs buckets the last 7 days oldest first', () {
    final entries = [
      _entry('a', DateTime(2026, 1, 7, 8), 60),
      _entry('b', DateTime(2026, 1, 7, 20), 30),
      _entry('c', DateTime(2026, 1, 1, 9), 120),
      _entry('old', DateTime(2025, 12, 31, 9), 999),
      _entry('future', DateTime(2026, 1, 8, 9), 999),
    ];

    expect(dailyTotalsSecs(entries, DateTime(2026, 1, 7, 12)), [
      120, 0, 0, 0, 0, 0, 90, //
    ]);
  });

  test('historyMood and historyStepResults read detailJson safely', () {
    final entry = _entry('a', DateTime(2026, 1, 5), 60).copyWith(
      detailJson:
          '{"mood":4,"steps":[{"stepId":"s1","title":"Hydrate",'
          '"status":"skipped","secs":12},{"bad":true}]}',
    );
    expect(historyMood(entry), 4);
    final results = historyStepResults(entry);
    expect(results.single.status, StepStatus.skipped);
    expect(results.single.secs, 12);

    final legacy = _entry('b', DateTime(2026, 1, 5), 60);
    expect(historyMood(legacy), isNull);
    expect(historyStepResults(legacy), isEmpty);

    final junk = legacy.copyWith(detailJson: '{not json');
    expect(historyMood(junk), isNull);
    expect(historyStepResults(junk), isEmpty);

    final outOfRange = legacy.copyWith(detailJson: '{"mood":9}');
    expect(historyMood(outOfRange), isNull);
  });
}

HistoryEntry _entry(
  String id,
  DateTime endedAt,
  int totalSecs, {
  String routineId = 'routine-1',
}) => HistoryEntry(
  id: id,
  routineId: routineId,
  startedAt: endedAt.subtract(Duration(seconds: totalSecs)),
  endedAt: endedAt,
  stepsCompleted: 1,
  totalTimeSecs: totalSecs,
);
