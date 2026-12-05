// Export/import I/O: turns repository data into export JSON and back.
// Validation of untrusted import bytes lives in import_validator.dart;
// this file only ever writes media using UUIDs it generates itself, never
// anything from the import file, so a validated bundle is safe to commit.
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/models/routine.dart';
import '../data/models/routine_step.dart';
import '../data/models/schedule.dart';
import '../data/repositories/routine_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/step_repository.dart';
import 'import_validator.dart';
import 'schedule_reminder_service.dart';

const _uuid = Uuid();
const kExportSchemaVersion = 1;

class BackupService {
  BackupService({
    required this.routineRepository,
    required this.stepRepository,
    required this.scheduleRepository,
  });

  final RoutineRepository routineRepository;
  final StepRepository stepRepository;
  final ScheduleRepository scheduleRepository;

  /// Builds the exportable map: routines with nested steps/schedules, plus
  /// a `media` map of base64-encoded bytes for any step media that exists
  /// under the app documents directory, so the export is self-contained.
  Future<Map<String, Object?>> buildExportMap() async {
    final appDocsPath = (await getApplicationDocumentsDirectory()).path;
    final media = <String, Object?>{};
    final routinesJson = <Object?>[];

    for (final routine in await routineRepository.list()) {
      final steps = await stepRepository.listByRoutine(routine.id);
      final schedules = await scheduleRepository.listByRoutine(routine.id);
      final stepsJson = <Object?>[];
      for (final step in steps) {
        final stepMap = <String, Object?>{
          'order': step.order,
          'title': step.title,
          'durationSecs': step.durationSecs,
          'notes': step.notes,
          'isBreak': step.isBreak,
        };
        final audio = await _embedMedia(step.audioPath, appDocsPath, media);
        if (audio != null) stepMap['audio'] = audio;
        final image = await _embedMedia(step.imagePath, appDocsPath, media);
        if (image != null) stepMap['image'] = image;
        stepsJson.add(stepMap);
      }
      routinesJson.add({
        'name': routine.name,
        'color': routine.color,
        'icon': routine.icon,
        'isTemplate': routine.isTemplate,
        'steps': stepsJson,
        'schedules': schedules
            .map(
              (schedule) => {
                'timeOfDay': schedule.timeOfDay,
                'repeatPattern': schedule.repeatPattern,
                'active': schedule.active,
              },
            )
            .toList(),
      });
    }

    return {
      'schemaVersion': kExportSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'routines': routinesJson,
      'media': media,
    };
  }

  Future<Map<String, Object?>?> _embedMedia(
    String? relativePath,
    String appDocsPath,
    Map<String, Object?> media,
  ) async {
    if (relativePath == null) return null;
    final file = _resolveMediaFile(relativePath, appDocsPath);
    if (file == null) return null;
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > kMaxMediaBytes) return null;
    final key = 'm${media.length}';
    media[key] = base64Encode(bytes);
    return {'path': relativePath, 'mediaKey': key};
  }

  /// Resolves [relativePath] against the app's `media/` directory, or
  /// returns null if it's absolute, contains `..`, or canonicalizes to
  /// somewhere outside that directory. Stored paths are always generated
  /// by [_writeMedia], but this guards against a tampered/corrupt record
  /// turning export into an arbitrary file read.
  File? _resolveMediaFile(String relativePath, String appDocsPath) {
    if (relativePath.isEmpty ||
        relativePath.startsWith('/') ||
        relativePath.startsWith(r'\') ||
        relativePath.contains('..') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(relativePath)) {
      return null;
    }
    final mediaDirPath = _canonicalize('$appDocsPath/media');
    final filePath = _canonicalize('$appDocsPath/$relativePath');
    if (filePath != mediaDirPath && !filePath.startsWith('$mediaDirPath/')) {
      return null;
    }
    return File(filePath);
  }

  String _canonicalize(String rawPath) =>
      Uri.file(rawPath).normalizePath().toFilePath();

  /// Writes the export JSON to a shareable temp file and returns its path.
  Future<File> writeExportFile(Map<String, Object?> data) async {
    final tempDir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${tempDir.path}/flowly-export-$stamp.json');
    await file.writeAsString(jsonEncode(data));
    return file;
  }

  /// Commits an already-validated bundle. Always creates brand-new
  /// routines/steps/schedules with fresh UUIDs: existing data is never
  /// looked up or overwritten.
  Future<int> commitImport(ImportBundle bundle) async {
    final appDocsPath = (await getApplicationDocumentsDirectory()).path;
    final mediaDir = Directory('$appDocsPath/media');
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }
    final now = DateTime.now().toUtc();
    final createdRoutineIds = <String>[];
    final createdStepIds = <String>[];
    final createdScheduleIds = <String>[];
    final createdMediaFiles = <File>[];

    try {
      for (final routine in bundle.routines) {
        final routineId = _uuid.v4();
        await routineRepository.save(
          Routine(
            id: routineId,
            name: routine.name,
            color: routine.color,
            icon: routine.icon,
            createdAt: now,
            updatedAt: now,
            isTemplate: routine.isTemplate,
          ),
        );
        createdRoutineIds.add(routineId);
        for (final step in routine.steps) {
          final stepId = _uuid.v4();
          final audioPath = await _writeMedia(
            mediaDir,
            step.audio,
            createdMediaFiles,
          );
          final imagePath = await _writeMedia(
            mediaDir,
            step.image,
            createdMediaFiles,
          );
          await stepRepository.save(
            RoutineStep(
              id: stepId,
              routineId: routineId,
              order: step.order,
              title: step.title,
              durationSecs: step.durationSecs,
              notes: step.notes,
              audioPath: audioPath,
              imagePath: imagePath,
              isBreak: step.isBreak,
            ),
          );
          createdStepIds.add(stepId);
        }
        for (final schedule in routine.schedules) {
          final scheduleId = _uuid.v4();
          await scheduleRepository.save(
            Schedule(
              id: scheduleId,
              routineId: routineId,
              timeOfDay: schedule.timeOfDay,
              repeatPattern: schedule.repeatPattern,
              active: schedule.active,
            ),
          );
          createdScheduleIds.add(scheduleId);
        }
        await ReminderScheduler.rescheduleRoutine(
          scheduleRepository,
          routineId,
        );
      }
      return bundle.routines.length;
    } catch (_) {
      await _rollbackCreatedImport(
        routineIds: createdRoutineIds,
        stepIds: createdStepIds,
        scheduleIds: createdScheduleIds,
        mediaFiles: createdMediaFiles,
      );
      rethrow;
    }
  }

  Future<String?> _writeMedia(
    Directory mediaDir,
    ImportMedia? media,
    List<File> createdMediaFiles,
  ) async {
    if (media == null) return null;
    final filename = '${_uuid.v4()}.${media.extension}';
    final file = File('${mediaDir.path}/$filename');
    await file.writeAsBytes(media.bytes);
    createdMediaFiles.add(file);
    return 'media/$filename';
  }

  Future<void> _rollbackCreatedImport({
    required List<String> routineIds,
    required List<String> stepIds,
    required List<String> scheduleIds,
    required List<File> mediaFiles,
  }) async {
    for (final scheduleId in scheduleIds.reversed) {
      try {
        await ReminderScheduler.cancel(scheduleId);
        await scheduleRepository.delete(scheduleId);
      } catch (_) {}
    }
    for (final stepId in stepIds.reversed) {
      try {
        await stepRepository.delete(stepId);
      } catch (_) {}
    }
    for (final routineId in routineIds.reversed) {
      try {
        await routineRepository.delete(routineId);
      } catch (_) {}
    }
    for (final file in mediaFiles.reversed) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
