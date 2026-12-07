// Validates untrusted Flowly export JSON before anything is written to
// disk. Pure Dart (no Flutter/IO deps) so it is easy to unit test and so
// no untrusted byte ever reaches a file path before being checked here.
//
// Security model: fail closed. Any structural problem (wrong type, missing
// field, oversized value, path traversal, unsupported schema) invalidates
// the whole import; nothing partial is ever returned for writing.
import 'dart:convert';
import 'dart:typed_data';

const kMaxImportJsonBytes = 2 * 1024 * 1024; // ~2MB cap on the whole file.
const kMaxMediaBytes = 5 * 1024 * 1024; // cap per embedded media blob.
const kMaxRoutines = 200;
const kMaxStepsTotal = 500;
const kMaxStepsPerRoutine = 500;
const kMaxSchedulesPerRoutine = 20;
const kMaxNameLength = 120;
const kMaxIdLength = 100;
const kMaxIconLength = 60;
const kMaxColorLength = 16;
const kMaxNotesLength = 2000;
const kMaxHistoryEntries = 10000;
const kMaxHistoryDetailLength = 20000;
const kMaxHistoryTotalSecs = 7 * 86400;
const kSupportedSchemaVersion = 1;

const kAudioExtensions = {'mp3', 'wav', 'm4a', 'aac', 'ogg'};
const kImageExtensions = {'jpg', 'jpeg', 'png', 'webp'};

final _colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');
final _timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
const _repeatPatterns = {'daily', 'weekdays', 'weekends'};
final _customDaysPattern = RegExp(r'^days:[1-7](,[1-7]){0,6}$');

/// True for every repeat pattern the scheduler understands.
bool isValidRepeatPattern(String value) =>
    _repeatPatterns.contains(value) || _customDaysPattern.hasMatch(value);

class ImportMedia {
  const ImportMedia({required this.extension, required this.bytes});

  final String extension;
  final Uint8List bytes;
}

class ImportStep {
  const ImportStep({
    required this.order,
    required this.title,
    required this.durationSecs,
    required this.notes,
    required this.isBreak,
    this.skipInShort = false,
    this.autoNext = false,
    this.audio,
    this.image,
  });

  final int order;
  final String title;
  final int durationSecs;
  final String notes;
  final bool isBreak;
  final bool skipInShort;
  final bool autoNext;
  final ImportMedia? audio;
  final ImportMedia? image;
}

class ImportSchedule {
  const ImportSchedule({
    required this.timeOfDay,
    required this.repeatPattern,
    required this.active,
    this.alarm = false,
  });

  final String timeOfDay;
  final String repeatPattern;
  final bool active;
  final bool alarm;
}

class ImportRoutine {
  const ImportRoutine({
    required this.name,
    required this.color,
    required this.icon,
    required this.isTemplate,
    required this.steps,
    required this.schedules,
  });

  final String name;
  final String color;
  final String icon;
  final bool isTemplate;
  final List<ImportStep> steps;
  final List<ImportSchedule> schedules;
}

class ImportHistory {
  const ImportHistory({
    required this.routineIndex,
    required this.startedAt,
    required this.endedAt,
    required this.stepsCompleted,
    required this.totalTimeSecs,
    this.detailJson,
  });

  /// Index into the bundle's routines; null = run of a since-deleted routine.
  final int? routineIndex;
  final DateTime startedAt;
  final DateTime endedAt;
  final int stepsCompleted;
  final int totalTimeSecs;
  final String? detailJson;
}

class ImportBundle {
  const ImportBundle(this.routines, {this.history = const []});

  final List<ImportRoutine> routines;
  final List<ImportHistory> history;
}

class ImportPreviewItem {
  const ImportPreviewItem({required this.name, required this.stepCount});

  final String name;
  final int stepCount;
}

class ImportValidationResult {
  const ImportValidationResult.valid(this.bundle, this.preview)
    : ok = true,
      errors = const [];

  const ImportValidationResult.invalid(this.errors)
    : ok = false,
      bundle = null,
      preview = const [];

  final bool ok;
  final List<String> errors;
  final ImportBundle? bundle;
  final List<ImportPreviewItem> preview;
}

/// Validates raw export-file bytes. Never throws: structural problems come
/// back as `ImportValidationResult.invalid` with human-readable reasons.
ImportValidationResult validateImport(Uint8List rawBytes) {
  if (rawBytes.length > kMaxImportJsonBytes) {
    return const ImportValidationResult.invalid(['File is larger than 2MB.']);
  }

  late final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(rawBytes));
  } catch (_) {
    return const ImportValidationResult.invalid(['File is not valid JSON.']);
  }

  if (decoded is! Map) {
    return const ImportValidationResult.invalid([
      'File is not a Flowly export.',
    ]);
  }
  final root = decoded;

  final schemaVersion = root['schemaVersion'];
  if (schemaVersion is! int || schemaVersion != kSupportedSchemaVersion) {
    return const ImportValidationResult.invalid([
      'Unsupported or missing schema version.',
    ]);
  }

  final mediaRaw = root['media'];
  if (mediaRaw != null && mediaRaw is! Map) {
    return const ImportValidationResult.invalid([
      'Media section is malformed.',
    ]);
  }
  final media = (mediaRaw as Map?)?.cast<Object?, Object?>() ?? const {};

  final routinesRaw = root['routines'];
  if (routinesRaw is! List) {
    return const ImportValidationResult.invalid(['Missing routines list.']);
  }
  if (routinesRaw.length > kMaxRoutines) {
    return const ImportValidationResult.invalid(['Too many routines.']);
  }

  final errors = <String>[];
  final routines = <ImportRoutine>[];
  final preview = <ImportPreviewItem>[];
  var totalSteps = 0;

  for (var i = 0; i < routinesRaw.length; i++) {
    final entry = routinesRaw[i];
    if (entry is! Map) {
      errors.add('Routine $i is malformed.');
      continue;
    }
    final routine = entry.cast<Object?, Object?>();

    final name = _string(routine['name'], max: kMaxNameLength);
    final color = _string(routine['color'], max: kMaxColorLength);
    final icon = _string(routine['icon'], max: kMaxIconLength);
    final isTemplate = routine['isTemplate'];
    if (name == null || name.isEmpty) {
      errors.add('Routine $i: name invalid.');
    }
    if (color == null || !_colorPattern.hasMatch(color)) {
      errors.add('Routine $i: color invalid.');
    }
    if (icon == null || icon.isEmpty) {
      errors.add('Routine $i: icon invalid.');
    }
    if (isTemplate is! bool) {
      errors.add('Routine $i: isTemplate invalid.');
    }
    // An old per-routine `autoNext` key is ignored: Auto-next is per step.

    final stepsRaw = routine['steps'];
    if (stepsRaw is! List || stepsRaw.length > kMaxStepsPerRoutine) {
      errors.add('Routine $i: steps invalid or too many.');
      continue;
    }
    final steps = <ImportStep>[];
    for (var j = 0; j < stepsRaw.length; j++) {
      final stepEntry = stepsRaw[j];
      if (stepEntry is! Map) {
        errors.add('Routine $i step $j is malformed.');
        continue;
      }
      final step = stepEntry.cast<Object?, Object?>();
      final title = _string(step['title'], max: kMaxNameLength);
      final notes = _string(step['notes'], max: kMaxNotesLength) ?? '';
      final durationSecs = step['durationSecs'];
      final isBreak = step['isBreak'];
      final order = step['order'];
      if (title == null || title.isEmpty) {
        errors.add('Routine $i step $j: title invalid.');
      }
      if (order is! int) {
        errors.add('Routine $i step $j: order invalid.');
      }
      if (durationSecs is! int || durationSecs <= 0 || durationSecs > 86400) {
        errors.add('Routine $i step $j: durationSecs invalid.');
      }
      if (isBreak is! bool) {
        errors.add('Routine $i step $j: isBreak invalid.');
      }
      // Optional: backups made before the short version have no key.
      final skipInShort = step['skipInShort'] ?? false;
      if (skipInShort is! bool) {
        errors.add('Routine $i step $j: skipInShort invalid.');
      }
      // Optional: backups made before per-step Auto-next have no key.
      final autoNext = step['autoNext'] ?? false;
      if (autoNext is! bool) {
        errors.add('Routine $i step $j: autoNext invalid.');
      }

      final audio = _media(
        step['audio'],
        media,
        kAudioExtensions,
        'Routine $i step $j audio',
        errors,
      );
      final image = _media(
        step['image'],
        media,
        kImageExtensions,
        'Routine $i step $j image',
        errors,
      );

      if (title != null &&
          order is int &&
          durationSecs is int &&
          isBreak is bool &&
          skipInShort is bool &&
          autoNext is bool) {
        steps.add(
          ImportStep(
            order: order,
            title: title,
            durationSecs: durationSecs,
            notes: notes,
            isBreak: isBreak,
            skipInShort: skipInShort,
            autoNext: autoNext,
            audio: audio,
            image: image,
          ),
        );
      }
    }
    totalSteps += steps.length;

    final schedulesRaw = routine['schedules'] ?? const [];
    if (schedulesRaw is! List ||
        schedulesRaw.length > kMaxSchedulesPerRoutine) {
      errors.add('Routine $i: schedules invalid or too many.');
      continue;
    }
    final schedules = <ImportSchedule>[];
    for (var j = 0; j < schedulesRaw.length; j++) {
      final scheduleEntry = schedulesRaw[j];
      if (scheduleEntry is! Map) {
        errors.add('Routine $i schedule $j is malformed.');
        continue;
      }
      final schedule = scheduleEntry.cast<Object?, Object?>();
      final timeOfDay = schedule['timeOfDay'];
      final repeatPattern = schedule['repeatPattern'];
      final active = schedule['active'];
      if (timeOfDay is! String || !_timePattern.hasMatch(timeOfDay)) {
        errors.add('Routine $i schedule $j: timeOfDay invalid.');
        continue;
      }
      if (repeatPattern is! String || !isValidRepeatPattern(repeatPattern)) {
        errors.add('Routine $i schedule $j: repeatPattern invalid.');
        continue;
      }
      if (active is! bool) {
        errors.add('Routine $i schedule $j: active invalid.');
        continue;
      }
      final alarm = schedule['alarm'] ?? false;
      if (alarm is! bool) {
        errors.add('Routine $i schedule $j: alarm invalid.');
        continue;
      }
      schedules.add(
        ImportSchedule(
          timeOfDay: timeOfDay,
          repeatPattern: repeatPattern,
          active: active,
          alarm: alarm,
        ),
      );
    }

    if (name != null &&
        name.isNotEmpty &&
        color != null &&
        _colorPattern.hasMatch(color) &&
        icon != null &&
        icon.isNotEmpty &&
        isTemplate is bool) {
      routines.add(
        ImportRoutine(
          name: name,
          color: color,
          icon: icon,
          isTemplate: isTemplate,
          steps: steps,
          schedules: schedules,
        ),
      );
      preview.add(ImportPreviewItem(name: name, stepCount: steps.length));
    }
  }

  if (totalSteps > kMaxStepsTotal) {
    errors.add('Import has more than $kMaxStepsTotal steps total.');
  }

  // Optional: backups made before run history was added have no key.
  final history = <ImportHistory>[];
  final historyRaw = root['history'];
  if (historyRaw != null) {
    if (historyRaw is! List || historyRaw.length > kMaxHistoryEntries) {
      errors.add('History is malformed or has too many entries.');
    } else {
      for (var i = 0; i < historyRaw.length; i++) {
        final entry = historyRaw[i];
        if (entry is! Map) {
          errors.add('History $i is malformed.');
          continue;
        }
        final routine = entry['routine'];
        final startedRaw = entry['startedAt'];
        final endedRaw = entry['endedAt'];
        final started = startedRaw is String
            ? DateTime.tryParse(startedRaw)
            : null;
        final ended = endedRaw is String ? DateTime.tryParse(endedRaw) : null;
        final stepsCompleted = entry['stepsCompleted'];
        final totalTimeSecs = entry['totalTimeSecs'];
        final detail = entry['detailJson'];
        var ok = true;
        if (routine != null &&
            (routine is! int || routine < 0 || routine >= routinesRaw.length)) {
          errors.add('History $i: routine invalid.');
          ok = false;
        }
        if (started == null || ended == null || ended.isBefore(started)) {
          errors.add('History $i: dates invalid.');
          ok = false;
        }
        if (stepsCompleted is! int ||
            stepsCompleted < 0 ||
            stepsCompleted > kMaxStepsPerRoutine) {
          errors.add('History $i: stepsCompleted invalid.');
          ok = false;
        }
        if (totalTimeSecs is! int ||
            totalTimeSecs < 0 ||
            totalTimeSecs > kMaxHistoryTotalSecs) {
          errors.add('History $i: totalTimeSecs invalid.');
          ok = false;
        }
        if (detail != null &&
            (detail is! String || detail.length > kMaxHistoryDetailLength)) {
          errors.add('History $i: detailJson invalid.');
          ok = false;
        }
        if (ok) {
          history.add(
            ImportHistory(
              routineIndex: routine as int?,
              startedAt: started!,
              endedAt: ended!,
              stepsCompleted: stepsCompleted as int,
              totalTimeSecs: totalTimeSecs as int,
              detailJson: detail as String?,
            ),
          );
        }
      }
    }
  }

  if (errors.isNotEmpty) {
    return ImportValidationResult.invalid(errors);
  }
  return ImportValidationResult.valid(
    ImportBundle(routines, history: history),
    preview,
  );
}

String? _string(Object? value, {required int max}) {
  if (value is! String) return null;
  if (value.isEmpty || value.length > max) return null;
  return value;
}

/// Validates an optional `{"path": "...", "mediaKey": "..."}` media
/// reference. The `path` string is only ever used to read the file
/// extension: it is rejected outright if absolute or containing `..`, and
/// the actual on-disk destination is always a freshly generated UUID
/// chosen by the importer, never anything from the import file.
ImportMedia? _media(
  Object? raw,
  Map<Object?, Object?> media,
  Set<String> allowedExtensions,
  String label,
  List<String> errors,
) {
  if (raw == null) return null;
  if (raw is! Map) {
    errors.add('$label is malformed.');
    return null;
  }
  final map = raw.cast<Object?, Object?>();
  final path = map['path'];
  final mediaKey = map['mediaKey'];
  if (path is! String || path.isEmpty) {
    errors.add('$label path invalid.');
    return null;
  }
  if (path.startsWith('/') ||
      path.startsWith(r'\') ||
      RegExp(r'^[A-Za-z]:').hasMatch(path) ||
      path.split(RegExp(r'[/\\]')).contains('..')) {
    errors.add('$label path is unsafe.');
    return null;
  }
  final extension = path.contains('.')
      ? path.split('.').last.toLowerCase()
      : '';
  if (!allowedExtensions.contains(extension)) {
    errors.add('$label has an unsupported file type.');
    return null;
  }
  if (mediaKey is! String || !media.containsKey(mediaKey)) {
    errors.add('$label references missing media data.');
    return null;
  }
  final base64Data = media[mediaKey];
  if (base64Data is! String) {
    errors.add('$label media data invalid.');
    return null;
  }
  late final Uint8List bytes;
  try {
    bytes = base64Decode(base64Data);
  } catch (_) {
    errors.add('$label media data is not valid base64.');
    return null;
  }
  if (bytes.isEmpty || bytes.length > kMaxMediaBytes) {
    errors.add('$label media is too large.');
    return null;
  }
  return ImportMedia(extension: extension, bytes: bytes);
}
