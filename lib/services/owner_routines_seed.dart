import 'package:uuid/uuid.dart';

import '../data/models/routine.dart';
import '../data/models/routine_step.dart';
import '../data/models/schedule.dart';
import '../data/repositories/routine_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/step_repository.dart';

const ownerRoutinesSeededKey = 'seed.ownerRoutinesV1';

/// (title, seconds, skip in short version), copied from the owner's previous
/// app; see docs/reference/routinery-screenshots.
const _morning = [
  ('Have warm water', 305, false),
  ('Meditation', 360, true),
  ('Plan and visualize the day in sun', 180, true),
  ('Exercises and make the bed', 480, true),
  ('Shower then namaj', 1200, false),
  ('Meal Preparation', 480, false),
  ('Getting dressed', 300, false),
  ('Eat breakfast', 600, false),
  ('Brush', 150, false),
  ('Skin Care, Makeup, Hijab', 900, false),
];

const _night = [
  ('Play music', 300, false),
  ('Talk to family', 900, false),
  ('Eat dinner', 900, false),
  ('Ginger Tea', 180, false),
  ('Journaling', 180, false),
  ('Bedtime meditation', 600, false),
  ('Isha prayer', 900, false),
  ('Meal Preparation & House Chores', 1800, false),
  ('Stretch then soft learning', 2700, false),
  ('Get ready for tomorrow', 300, false),
  ('Brush', 150, false),
  ('Skincare', 300, false),
  ('Visualization', 150, false),
  ('Envision your future self', 60, false),
  ('Set alarm', 30, false),
  ('Make bed', 180, false),
  ('Reading', 600, false),
];

/// Adds the owner's Morning Routine and Night Ritual with daily reminders,
/// once. Skips a routine whose name already exists so it never duplicates.
Future<void> seedOwnerRoutines({
  required RoutineRepository routines,
  required StepRepository steps,
  required ScheduleRepository schedules,
  required SettingsRepository settings,
}) async {
  if (settings.flag(ownerRoutinesSeededKey)) return;
  final existing = {
    for (final r in await routines.list()) r.name.trim().toLowerCase(),
  };
  const uuid = Uuid();
  final now = DateTime.now().toUtc();
  for (final (name, color, icon, time, items) in [
    ('Morning Routine', '#F97316', 'sunny', '07:10', _morning),
    ('Night Ritual', '#2563EB', 'night', '20:00', _night),
  ]) {
    if (existing.contains(name.toLowerCase())) continue;
    final routineId = uuid.v4();
    await routines.save(
      Routine(
        id: routineId,
        name: name,
        color: color,
        icon: icon,
        createdAt: now,
        updatedAt: now,
        isTemplate: false,
      ),
    );
    for (final (i, (title, secs, skip)) in items.indexed) {
      await steps.save(
        RoutineStep(
          id: uuid.v4(),
          routineId: routineId,
          order: i,
          title: title,
          durationSecs: secs,
          notes: '',
          skipInShort: skip,
        ),
      );
    }
    await schedules.save(
      Schedule(
        id: uuid.v4(),
        routineId: routineId,
        timeOfDay: time,
        repeatPattern: 'daily',
        active: true,
      ),
    );
  }
  await settings.setFlag(ownerRoutinesSeededKey, true);
}
