import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/local/hive_bootstrap.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/session_repository.dart';
import 'backup_service.dart' show kSnapshotRelativePath;
import 'schedule_reminder_service.dart';

/// Wipes all local routine data: routines, steps, schedules, history,
/// the active session, scheduled reminders, imported/attached media files,
/// the Auto Backup snapshot and export files. Settings (theme, TTS mute) and
/// the encrypted Hive key are kept.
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
    await ReminderScheduler.cancelNudge();
    await sessionRepository.clear();
    await boxes.routines.clear();
    await boxes.steps.clear();
    await boxes.schedules.clear();
    await boxes.history.clear();
    await deleteLocalFiles();
  }

  /// Media, the plaintext Auto Backup snapshot (and its .tmp/.failed
  /// siblings) and leftover export files. The snapshot must go too, or
  /// `restoreSnapshotIfEmpty` brings everything back on the next launch.
  static Future<void> deleteLocalFiles() async {
    final appDocs = await getApplicationDocumentsDirectory();
    final support = await getApplicationSupportDirectory();
    for (final dir in [
      Directory('${appDocs.path}/media'),
      File('${support.path}/$kSnapshotRelativePath').parent,
    ]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    final temp = await getTemporaryDirectory();
    if (!await temp.exists()) return;
    await for (final entity in temp.list()) {
      final name = entity.uri.pathSegments.last;
      if (entity is File &&
          name.startsWith('flowly-export-') &&
          name.endsWith('.json')) {
        await entity.delete();
      }
    }
  }
}
