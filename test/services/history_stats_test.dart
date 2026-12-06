import 'package:flowly/data/models/history_entry.dart';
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
