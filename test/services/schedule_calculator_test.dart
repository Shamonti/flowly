import 'package:flowly/data/models/schedule.dart';
import 'package:flowly/services/schedule_calculator.dart';
import 'package:flowly/services/schedule_reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const schedule = Schedule(
    id: 'schedule-1',
    routineId: 'routine-1',
    timeOfDay: '09:30',
    repeatPattern: 'daily',
    active: true,
  );

  test('returns today when time is still ahead', () {
    final now = DateTime(2026, 1, 5, 8);

    expect(nextScheduleFire(schedule, now), DateTime(2026, 1, 5, 9, 30));
  });

  test('returns tomorrow when today already passed', () {
    final now = DateTime(2026, 1, 5, 10);

    expect(nextScheduleFire(schedule, now), DateTime(2026, 1, 6, 9, 30));
  });

  test('skips weekends for weekday schedules', () {
    final now = DateTime(2026, 1, 2, 10);
    final weekdaySchedule = Schedule(
      id: 'schedule-1',
      routineId: 'routine-1',
      timeOfDay: '09:30',
      repeatPattern: 'weekdays',
      active: true,
    );

    expect(nextScheduleFire(weekdaySchedule, now), DateTime(2026, 1, 5, 9, 30));
  });

  test('scheduleFiresOn matches the repeat pattern', () {
    final saturday = DateTime(2026, 1, 3);
    final monday = DateTime(2026, 1, 5);
    expect(scheduleFiresOn('daily', saturday), isTrue);
    expect(scheduleFiresOn('weekdays', saturday), isFalse);
    expect(scheduleFiresOn('weekdays', monday), isTrue);
    expect(scheduleFiresOn('weekends', saturday), isTrue);
    expect(scheduleFiresOn('weekends', monday), isFalse);
  });

  test('days: pattern fires on listed weekdays only', () {
    expect(scheduleFiresOn('days:1,3', DateTime(2026, 1, 5)), isTrue);
    expect(scheduleFiresOn('days:1,3', DateTime(2026, 1, 6)), isFalse);
  });

  test('next-day roll keeps the wall-clock time', () {
    final now = DateTime(2026, 3, 28, 10);
    expect(nextScheduleFire(schedule, now), DateTime(2026, 3, 29, 9, 30));
  });

  test('scheduleNotificationId is stable, slotted and in range', () {
    expect(scheduleNotificationId('a', 0), scheduleNotificationId('a', 0));
    expect(
      scheduleNotificationId('a', 0),
      isNot(scheduleNotificationId('a', 1)),
    );
    for (final id in ['a', 'schedule-1', '', 'ünï']) {
      for (var slot = 0; slot < 8; slot++) {
        expect(
          scheduleNotificationId(id, slot),
          inInclusiveRange(0, 0x7FFFFFFF),
        );
      }
    }
  });
}
