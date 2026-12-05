import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/local/hive_bootstrap.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/session_repository.dart';
import 'schedule_reminder_service.dart';

/// Wipes all local routine data: routines, steps, schedules, history,
/// the active session, scheduled reminders, and imported/attached media
/// files. Settings (theme, TTS mute) and the encrypted Hive key are kept.
class DeleteAllService {
  const DeleteAllService({
    required this.boxes,
    required this.scheduleRepository,
    required this.sessionRepository,
  });

  final FlowlyBoxes boxes;
  final ScheduleRepository scheduleRepository;
  final SessionRepository sessionRepository;

  Future<void> run() async {
    for (final schedule in await scheduleRepository.listAll()) {
      await ReminderScheduler.cancel(schedule.id);
    }
    await sessionRepository.clear();
    await boxes.routines.clear();
    await boxes.steps.clear();
    await boxes.schedules.clear();
    await boxes.history.clear();

    final appDocs = await getApplicationDocumentsDirectory();
    final mediaDir = Directory('${appDocs.path}/media');
    if (await mediaDir.exists()) {
      await mediaDir.delete(recursive: true);
    }
  }
}
