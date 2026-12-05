import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/local/hive_bootstrap.dart';
import 'data/repositories/providers.dart';
import 'data/repositories/schedule_repository.dart';
import 'services/schedule_reminder_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Lets RunnerScreen receive notification button taps from the
  // foreground service's background isolate.
  FlutterForegroundTask.initCommunicationPort();
  final boxes = await HiveBootstrap().init();
  final launchRoutineId = await ReminderScheduler.consumeLaunchRoutineId();
  await ReminderScheduler.initialize(initialRoutineId: launchRoutineId);
  await ReminderScheduler.rescheduleAll(
    HiveScheduleRepository(boxes.schedules),
  );
  runApp(
    ProviderScope(
      overrides: [flowlyBoxesProvider.overrideWithValue(boxes)],
      child: FlowlyApp(initialReminderRoutineId: launchRoutineId),
    ),
  );
}
