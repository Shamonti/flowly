import '../data/models/schedule.dart';

DateTime nextScheduleFire(Schedule schedule, DateTime now) {
  final parts = schedule.timeOfDay.split(':');
  if (parts.length != 2) {
    throw FormatException('Invalid schedule time: ${schedule.timeOfDay}');
  }
  final hour = int.parse(parts[0]);
  final minute = int.parse(parts[1]);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    throw FormatException('Invalid schedule time: ${schedule.timeOfDay}');
  }

  var candidate = DateTime(now.year, now.month, now.day, hour, minute);
  if (!candidate.isAfter(now)) {
    candidate = DateTime(
      candidate.year,
      candidate.month,
      candidate.day + 1,
      hour,
      minute,
    );
  }
  while (!scheduleFiresOn(schedule.repeatPattern, candidate)) {
    candidate = DateTime(
      candidate.year,
      candidate.month,
      candidate.day + 1,
      hour,
      minute,
    );
  }
  return candidate;
}

/// Whether a schedule with this repeat pattern fires on [day].
bool scheduleFiresOn(String pattern, DateTime day) {
  return switch (pattern) {
    'weekdays' => day.weekday <= DateTime.friday,
    'weekends' => day.weekday >= DateTime.saturday,
    _ when pattern.startsWith('days:') =>
      pattern.substring(5).split(',').contains('${day.weekday}'),
    _ => true,
  };
}
