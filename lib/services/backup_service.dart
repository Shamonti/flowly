// Export/import I/O: turns repository data into export JSON and back.
// Validation of untrusted import bytes lives in import_validator.dart;
// this file only ever writes media using UUIDs it generates itself, never
// anything from the import file, so a validated bundle is safe to commit.
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/models/history_entry.dart';
import '../data/models/routine.dart';
import '../data/models/routine_step.dart';
import '../data/models/schedule.dart';
import '../data/repositories/history_repository.dart';
import '../data/repositories/routine_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/step_repository.dart';
import 'import_validator.dart';
import 'media_store.dart' show resolveMediaFile;
import 'schedule_reminder_service.dart';

const _uuid = Uuid();
const kExportSchemaVersion = 1;

/// routineId given to restored runs whose routine had been deleted.
const kDeletedRoutineId = 'deleted-routine';

/// Path, under the app support (`files/`) dir, of the only file Android Auto
/// Backup copies to the user's Google account; must match res/xml/*rules.xml.
const kSnapshotRelativePath = 'backup/flowly-routines.json';

class BackupService {
  BackupService({
    required this.routineRepository,
    required this.stepRepository,
    required this.scheduleRepository,
    required this.historyRepository,
  });

  final RoutineRepository routineRepository;
  final StepRepository stepRepository;
  final ScheduleRepository scheduleRepository;
  final HistoryRepository historyRepository;

  /// Builds the exportable map: routines with nested steps/schedules, plus
  /// a `media` map of base64-encoded bytes for any step media that exists
  /// under the app documents directory, so the export is self-contained.
  Future<Map<String, Object?>> buildExportMap({
    bool includeMedia = true,
    bool includeHistoryDetail = true,
    int? maxHistory,
  }) async {
    final appDocsPath = (await getApplicationDocumentsDirectory()).path;
    final media = <String, Object?>{};
    final routinesJson = <Object?>[];
    final routineIndex = <String, int>{};

    for (final routine in await routineRepository.list()) {
      routineIndex[routine.id] = routinesJson.length;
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
          'skipInShort': step.skipInShort,
          'autoNext': step.autoNext,
        };
        if (includeMedia) {
          final audio = await _embedMedia(step.audioPath, appDocsPath, media);
          if (audio != null) stepMap['audio'] = audio;
          final image = await _embedMedia(step.imagePath, appDocsPath, media);
          if (image != null) stepMap['image'] = image;
        }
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
                'alarm': schedule.alarm,
              },
            )
            .toList(),
      });
    }

    // Newest first; repository already sorts that way.
    // Skip runs the validator would reject: one bad run must not make the
    // whole snapshot (routines included) fail restore.
    var entries = (await historyRepository.list())
        .where(
          (e) =>
              !e.endedAt.isBefore(e.startedAt) &&
              e.totalTimeSecs >= 0 &&
              e.totalTimeSecs <= kMaxHistoryTotalSecs &&
              e.stepsCompleted >= 0 &&
              e.stepsCompleted <= kMaxStepsPerRoutine,
        )
        .take(
          maxHistory == null
              ? kMaxHistoryEntries
              : min(maxHistory, kMaxHistoryEntries),
        )
        .toList();
    final historyJson = [
      for (final e in entries)
        {
          'routine': routineIndex[e.routineId],
          'startedAt': e.startedAt.toIso8601String(),
          'endedAt': e.endedAt.toIso8601String(),
          'stepsCompleted': e.stepsCompleted,
          'totalTimeSecs': e.totalTimeSecs,
          'detailJson':
              includeHistoryDetail &&
                  (e.detailJson?.length ?? 0) <= kMaxHistoryDetailLength
              ? e.detailJson
              : null,
        },
    ];

    return {
      'schemaVersion': kExportSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'routines': routinesJson,
      'history': historyJson,
      'media': media,
    };
  }

  Future<Map<String, Object?>?> _embedMedia(
    String? relativePath,
    String appDocsPath,
    Map<String, Object?> media,
  ) async {
    if (relativePath == null) return null;
    final file = resolveMediaFile(relativePath, appDocsPath);
    if (file == null) return null;
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > kMaxMediaBytes) return null;
    final key = 'm${media.length}';
    media[key] = base64Encode(bytes);
    return {'path': relativePath, 'mediaKey': key};
  }

  /// Writes the export JSON to a shareable temp file and returns its path.
  Future<File> writeExportFile(Map<String, Object?> data) async {
    final tempDir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${tempDir.path}/flowly-export-$stamp.json');
    await file.writeAsString(jsonEncode(data));
    return file;
  }

  Future<File> snapshotFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/$kSnapshotRelativePath',
  );

  /// Writes the Auto Backup snapshot. If the JSON would exceed the import
  /// cap it drops media, then history detail, then the oldest history, so the
  /// restore can always pass validation.
  Future<void> writeSnapshot() async {
    var bytes = utf8.encode(jsonEncode(await buildExportMap()));
    if (bytes.length > kMaxImportJsonBytes) {
      bytes = utf8.encode(
        jsonEncode(await buildExportMap(includeMedia: false)),
      );
    }
    if (bytes.length > kMaxImportJsonBytes) {
      bytes = utf8.encode(
        jsonEncode(
          await buildExportMap(
            includeMedia: false,
            includeHistoryDetail: false,
          ),
        ),
      );
    }
    var maxHistory = (await historyRepository.list()).length;
    while (bytes.length > kMaxImportJsonBytes && maxHistory > 0) {
      maxHistory ~/= 2;
      bytes = utf8.encode(
        jsonEncode(
          await buildExportMap(
            includeMedia: false,
            includeHistoryDetail: false,
            maxHistory: maxHistory,
          ),
        ),
      );
    }
    final file = await snapshotFile();
    await file.parent.create(recursive: true);
    // Write-then-rename so a crash never leaves a half-written backup.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  /// After a reinstall, Android restores the snapshot before first launch.
  /// Imports it only into an empty store; returns how many routines came back.
  Future<int> restoreSnapshotIfEmpty() async {
    final file = await snapshotFile();
    if (!await file.exists()) return 0;
    if ((await routineRepository.list()).isNotEmpty) return 0;
    // Routines may all be deleted while runs remain: don't restore twice.
    if ((await historyRepository.list()).isNotEmpty) return 0;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      return 0;
    }
    final result = validateImport(bytes);
    if (!result.ok) {
      // Keep the bad copy: the next writeSnapshot overwrites the original.
      await file.copy(file.path.replaceFirst('.json', '.failed.json'));
      return 0;
    }
    return commitImport(result.bundle!, includeHistory: true);
  }

  /// Commits an already-validated bundle. Always creates brand-new
  /// routines/steps/schedules with fresh UUIDs: existing data is never
  /// looked up or overwritten.
  Future<int> commitImport(
    ImportBundle bundle, {
    bool includeHistory = false,
  }) async {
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
    final createdHistoryIds = <String>[];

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
              skipInShort: step.skipInShort,
              autoNext: step.autoNext,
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
              alarm: schedule.alarm,
            ),
          );
          createdScheduleIds.add(scheduleId);
        }
        await ReminderScheduler.rescheduleRoutine(
          scheduleRepository,
          routineId,
        );
      }
      if (includeHistory) {
        for (final h in bundle.history) {
          final id = _uuid.v4();
          final index = h.routineIndex;
          await historyRepository.save(
            HistoryEntry(
              id: id,
              routineId: index == null
                  ? kDeletedRoutineId
                  : createdRoutineIds[index],
              startedAt: h.startedAt,
              endedAt: h.endedAt,
              stepsCompleted: h.stepsCompleted,
              totalTimeSecs: h.totalTimeSecs,
              detailJson: h.detailJson,
            ),
          );
          createdHistoryIds.add(id);
        }
      }
      return bundle.routines.length;
    } catch (_) {
      await _rollbackCreatedImport(
        historyIds: createdHistoryIds,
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
    required List<String> historyIds,
    required List<String> routineIds,
    required List<String> stepIds,
    required List<String> scheduleIds,
    required List<File> mediaFiles,
  }) async {
    for (final historyId in historyIds.reversed) {
      try {
        await historyRepository.delete(historyId);
      } catch (_) {}
    }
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
