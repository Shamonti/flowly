import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/local/hive_bootstrap.dart';
import 'data/repositories/providers.dart';
import 'data/repositories/history_repository.dart';
import 'data/repositories/routine_repository.dart';
import 'data/repositories/schedule_repository.dart';
import 'data/repositories/settings_repository.dart';
import 'data/repositories/step_repository.dart';
import 'services/backup_service.dart';
import 'services/owner_routines_seed.dart';
import 'services/schedule_reminder_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Lets RunnerScreen receive notification button taps from the
  // foreground service's background isolate.
  FlutterForegroundTask.initCommunicationPort();
  final boxes = await HiveBootstrap().init();
  final schedules = HiveScheduleRepository(boxes.schedules);
  final routines = HiveRoutineRepository(boxes.routines);
  final steps = HiveStepRepository(boxes.steps);
  final launchRoutineId = await ReminderScheduler.consumeLaunchRoutineId();
  // Before the restore: commitImport registers reminders via Workmanager.
  await ReminderScheduler.initialize(initialRoutineId: launchRoutineId);
  // Before the seed, so a reinstall restores the user's own routines and the
  // seed then skips them by name instead of duplicating them.
  try {
    await BackupService(
      routineRepository: routines,
      stepRepository: steps,
      scheduleRepository: schedules,
      historyRepository: HiveHistoryRepository(boxes.history),
    ).restoreSnapshotIfEmpty();
  } catch (e) {
    // A bad backup must never block launch; the snapshot file stays on disk.
    debugPrint('Snapshot restore failed: ${e.runtimeType}');
  }
  // Before rescheduleAll so the seeded reminders register on this launch.
  await seedOwnerRoutines(
    routines: routines,
    steps: steps,
    schedules: schedules,
    settings: HiveSettingsRepository(boxes.meta),
  );
  await ReminderScheduler.rescheduleAll(schedules);
  runApp(
    ProviderScope(
      overrides: [flowlyBoxesProvider.overrideWithValue(boxes)],
      child: FlowlyApp(initialReminderRoutineId: launchRoutineId),
    ),
  );
}
