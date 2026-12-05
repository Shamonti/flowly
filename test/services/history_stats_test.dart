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
}

HistoryEntry _entry(String id, DateTime endedAt, int totalSecs) => HistoryEntry(
  id: id,
  routineId: 'routine-1',
  startedAt: endedAt.subtract(Duration(seconds: totalSecs)),
  endedAt: endedAt,
  stepsCompleted: 1,
  totalTimeSecs: totalSecs,
);
