import 'dart:convert';
import 'dart:io';

import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/services/history_stats.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/models/schedule.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/schedule_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/services/backup_service.dart';
import 'package:flowly/services/delete_all_service.dart';
import 'package:flowly/services/import_validator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

class _MemoryRoutineRepository implements RoutineRepository {
  final saved = <String, Routine>{};

  @override
  Future<Routine?> get(String id) async => saved[id];

  @override
  Future<List<Routine>> list() async => saved.values.toList();

  @override
  Future<void> save(Routine routine) async {
    saved[routine.id] = routine;
  }

  @override
  Future<void> delete(String id) async {
    saved.remove(id);
  }
}

class _MemoryStepRepository implements StepRepository {
  final saved = <String, RoutineStep>{};

  @override
  Future<RoutineStep?> get(String id) async => saved[id];

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async =>
      saved.values.where((step) => step.routineId == routineId).toList();

  @override
  Future<void> save(RoutineStep step) async {
    saved[step.id] = step;
  }

  @override
  Future<void> delete(String id) async {
    saved.remove(id);
  }
}

class _MemoryHistoryRepository implements HistoryRepository {
  final saved = <String, HistoryEntry>{};

  @override
  Future<List<HistoryEntry>> list() async =>
      saved.values.toList()..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  @override
  Future<List<HistoryEntry>> listByRoutine(String routineId) async =>
      (await list()).where((e) => e.routineId == routineId).toList();

  @override
  Future<void> save(HistoryEntry entry) async {
    saved[entry.id] = entry;
  }

  @override
  Future<void> delete(String id) async {
    saved.remove(id);
  }
}

class _FailingHistoryRepository extends _MemoryHistoryRepository {
  var _saves = 0;

  @override
  Future<void> save(HistoryEntry entry) async {
    if (++_saves > 1) throw StateError('history write failed');
    await super.save(entry);
  }
}

class _FailingStepRepository implements StepRepository {
  @override
  Future<RoutineStep?> get(String id) async => null;

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async => [];

  @override
  Future<void> save(RoutineStep step) async {
    throw StateError('step write failed');
  }

  @override
  Future<void> delete(String id) async {}
}

class _MemoryScheduleRepository implements ScheduleRepository {
  final saved = <String, Schedule>{};

  @override
  Future<Schedule?> get(String id) async => saved[id];

  @override
  Future<List<Schedule>> listActive() async =>
      saved.values.where((schedule) => schedule.active).toList();

  @override
  Future<List<Schedule>> listAll() async => saved.values.toList();

  @override
  Future<List<Schedule>> listByRoutine(String routineId) async => saved.values
      .where((schedule) => schedule.routineId == routineId)
      .toList();

  @override
  Future<void> save(Schedule schedule) async {
    saved[schedule.id] = schedule;
  }

  @override
  Future<void> delete(String id) async {
    saved.remove(id);
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('flowly_backup_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, (call) async {
          switch (call.method) {
            case 'getApplicationDocumentsDirectory':
            case 'getApplicationSupportDirectory':
            case 'getTemporaryDirectory':
              return dir.path;
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    await dir.delete(recursive: true);
  });

  test('commitImport rolls back new data if a later write fails', () async {
    final routineRepository = _MemoryRoutineRepository();
    final service = BackupService(
      routineRepository: routineRepository,
      stepRepository: _FailingStepRepository(),
      scheduleRepository: _MemoryScheduleRepository(),
      historyRepository: _MemoryHistoryRepository(),
    );
    final bundle = ImportBundle([
      ImportRoutine(
        name: 'Morning',
        color: '#0EA5A4',
        icon: 'sunny',
        isTemplate: false,
        steps: [
          ImportStep(
            order: 0,
            title: 'Stretch',
            durationSecs: 60,
            notes: '',
            isBreak: false,
            audio: ImportMedia(
              extension: 'mp3',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ),
        ],
        schedules: const [],
      ),
    ]);

    await expectLater(service.commitImport(bundle), throwsStateError);

    expect(routineRepository.saved, isEmpty);
    final mediaFiles = await Directory('${dir.path}/media').list().toList();
    expect(mediaFiles, isEmpty);
  });

  test('buildExportMap skips a step media path that escapes media/', () async {
    final secretFile = File('${dir.path}/secret.txt')
      ..writeAsStringSync('top secret');
    final routineRepository = _MemoryRoutineRepository()
      ..save(
        Routine(
          id: 'r1',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );
    final stepRepository = _MemoryStepRepository()
      ..save(
        const RoutineStep(
          id: 's1',
          routineId: 'r1',
          order: 0,
          title: 'Stretch',
          durationSecs: 60,
          notes: '',
          audioPath: '../secret.txt',
        ),
      );
    final service = BackupService(
      routineRepository: routineRepository,
      stepRepository: stepRepository,
      scheduleRepository: _MemoryScheduleRepository(),
      historyRepository: _MemoryHistoryRepository(),
    );

    final map = await service.buildExportMap();

    final routinesJson = map['routines'] as List;
    final stepsJson = (routinesJson.single as Map)['steps'] as List;
    expect((stepsJson.single as Map).containsKey('audio'), isFalse);
    expect(map['media'], isEmpty);
    expect(secretFile.existsSync(), isTrue); // sanity: file was really there
  });

  group('Auto Backup snapshot', () {
    BackupService serviceWith({
      _MemoryRoutineRepository? routines,
      _MemoryStepRepository? steps,
      _MemoryScheduleRepository? schedules,
      _MemoryHistoryRepository? history,
    }) => BackupService(
      routineRepository: routines ?? _MemoryRoutineRepository(),
      stepRepository: steps ?? _MemoryStepRepository(),
      scheduleRepository: schedules ?? _MemoryScheduleRepository(),
      historyRepository: history ?? _MemoryHistoryRepository(),
    );

    Routine routine(String id, String name) => Routine(
      id: id,
      name: name,
      color: '#0EA5A4',
      icon: 'sunny',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      isTemplate: false,
    );

    File snapshot() => File('${dir.path}/$kSnapshotRelativePath');

    test('write then restore after reinstall brings routines back', () async {
      Directory('${dir.path}/media').createSync();
      File('${dir.path}/media/pic.png').writeAsBytesSync([9, 8, 7]);
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        steps: _MemoryStepRepository()
          ..save(
            const RoutineStep(
              id: 's1',
              routineId: 'r1',
              order: 0,
              title: 'Read',
              durationSecs: 600,
              notes: 'fiction',
              imagePath: 'media/pic.png',
              skipInShort: true,
              autoNext: true,
            ),
          ),
        schedules: _MemoryScheduleRepository()
          ..save(
            const Schedule(
              id: 'c1',
              routineId: 'r1',
              timeOfDay: '21:00',
              repeatPattern: 'daily',
              active: true,
            ),
          ),
      ).writeSnapshot();
      expect(snapshot().existsSync(), isTrue);
      expect(File('${snapshot().path}.tmp').existsSync(), isFalse);

      // Fresh install: empty stores, media dir gone, snapshot restored.
      Directory('${dir.path}/media').deleteSync(recursive: true);
      final routines = _MemoryRoutineRepository();
      final steps = _MemoryStepRepository();
      final schedules = _MemoryScheduleRepository();
      final count = await serviceWith(
        routines: routines,
        steps: steps,
        schedules: schedules,
      ).restoreSnapshotIfEmpty();

      expect(count, 1);
      final restored = routines.saved.values.single;
      expect(restored.name, 'Evening');
      final step = steps.saved.values.single;
      expect(
        (
          step.routineId,
          step.title,
          step.notes,
          step.skipInShort,
          step.autoNext,
        ),
        (restored.id, 'Read', 'fiction', true, true),
      );
      expect(File('${dir.path}/${step.imagePath}').readAsBytesSync(), [
        9,
        8,
        7,
      ]);
      final schedule = schedules.saved.values.single;
      expect((schedule.routineId, schedule.timeOfDay), (restored.id, '21:00'));
    });

    test('restore does nothing when routines already exist', () async {
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
      ).writeSnapshot();
      final routines = _MemoryRoutineRepository()..save(routine('x', 'Mine'));

      expect(await serviceWith(routines: routines).restoreSnapshotIfEmpty(), 0);
      expect(routines.saved.keys, ['x']);
    });

    test('restore without a snapshot returns 0', () async {
      expect(await serviceWith().restoreSnapshotIfEmpty(), 0);
    });

    test('delete-all files wipe the snapshot so nothing restores', () async {
      final service = serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
      );
      await service.writeSnapshot();
      File('${snapshot().path}.tmp').writeAsStringSync('x');
      final export = await service.writeExportFile({'a': 1});
      final unrelated = File('${dir.path}/keep.json')..writeAsStringSync('k');

      await DeleteAllService.deleteLocalFiles();

      expect(Directory('${dir.path}/backup').existsSync(), isFalse);
      expect(export.existsSync(), isFalse);
      expect(unrelated.existsSync(), isTrue);
      expect(await serviceWith().restoreSnapshotIfEmpty(), 0);
    });

    test('snapshot over the import cap drops media but stays valid', () async {
      Directory('${dir.path}/media').createSync();
      // 2MB raw is ~2.7MB once base64-encoded: over kMaxImportJsonBytes.
      File('${dir.path}/media/big.mp3')
          .writeAsBytesSync(List.filled(2 * 1024 * 1024, 1));
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        steps: _MemoryStepRepository()
          ..save(
            const RoutineStep(
              id: 's1',
              routineId: 'r1',
              order: 0,
              title: 'Listen',
              durationSecs: 60,
              notes: '',
              audioPath: 'media/big.mp3',
            ),
          ),
      ).writeSnapshot();

      final result = validateImport(snapshot().readAsBytesSync());
      expect(result.ok, isTrue, reason: result.errors.join('; '));
      final step = result.bundle!.routines.single.steps.single;
      expect((step.title, step.audio), ('Listen', null));
    });

    HistoryEntry run(
      String id,
      String routineId,
      DateTime start, {
      String? detail,
      int secs = 600,
    }) => HistoryEntry(
      id: id,
      routineId: routineId,
      startedAt: start,
      endedAt: start.add(Duration(seconds: secs)),
      stepsCompleted: 2,
      totalTimeSecs: secs,
      detailJson: detail,
    );

    test('history round trip maps runs to restored routines', () async {
      final now = DateTime.now();
      final detail = jsonEncode({'mood': 4, 'steps': []});
      final history = _MemoryHistoryRepository()
        ..saved.addAll({
          'h1': run('h1', 'r1', now.subtract(const Duration(hours: 3))),
          'h2': run('h2', 'r2', now.subtract(const Duration(days: 1))),
          'h3': run(
            'h3',
            'gone',
            now.subtract(const Duration(days: 2)),
            detail: detail,
          ),
        });
      await serviceWith(
        routines: _MemoryRoutineRepository()
          ..save(routine('r1', 'Morning'))
          ..save(routine('r2', 'Night')),
        history: history,
      ).writeSnapshot();

      final routines = _MemoryRoutineRepository();
      final restoredHistory = _MemoryHistoryRepository();
      await serviceWith(
        routines: routines,
        history: restoredHistory,
      ).restoreSnapshotIfEmpty();

      final idOf = {for (final r in routines.saved.values) r.name: r.id};
      final byStart = {
        for (final e in restoredHistory.saved.values) e.startedAt: e,
      };
      expect(byStart.length, 3);
      for (final (orig, routineId) in [
        (history.saved['h1']!, idOf['Morning']),
        (history.saved['h2']!, idOf['Night']),
        (history.saved['h3']!, 'deleted-routine'),
      ]) {
        final e = byStart[orig.startedAt]!;
        expect(e.routineId, routineId);
        expect(e.endedAt, orig.endedAt);
        expect(e.totalTimeSecs, orig.totalTimeSecs);
        expect(e.stepsCompleted, orig.stepsCompleted);
        expect(e.detailJson, orig.detailJson);
      }
      final before = history.saved.values;
      final after = restoredHistory.saved.values;
      expect(currentDailyStreak(after, now), currentDailyStreak(before, now));
      expect(totalHistoryTimeSecs(after), totalHistoryTimeSecs(before));
    });

    test('restore with existing routines writes no history', () async {
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        history: _MemoryHistoryRepository()
          ..saved['h1'] = run('h1', 'r1', DateTime.now()),
      ).writeSnapshot();
      final history = _MemoryHistoryRepository();

      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('x', 'Mine')),
        history: history,
      ).restoreSnapshotIfEmpty();

      expect(history.saved, isEmpty);
    });

    test(
      'history over the cap keeps the snapshot valid and newest runs',
      () async {
        final base = DateTime(2026, 1, 1);
        final big = 'x' * 15000;
        final history = _MemoryHistoryRepository();
        for (var i = 0; i < 10000; i++) {
          history.saved['h$i'] = run(
            'h$i',
            'r1',
            base.add(Duration(minutes: i)),
            detail: big,
          );
        }
        await serviceWith(
          routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
          history: history,
        ).writeSnapshot();

        final result = validateImport(snapshot().readAsBytesSync());
        expect(result.ok, isTrue, reason: result.errors.join('; '));
        final kept = result.bundle!.history;
        expect(kept, isNotEmpty);
        // Newest first, and the newest run survived.
        expect(kept.first.startedAt, base.add(const Duration(minutes: 9999)));
      },
    );

    test('failed history save rolls everything back', () async {
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        history: _MemoryHistoryRepository()
          ..saved['h1'] = run('h1', 'r1', DateTime.now())
          ..saved['h2'] = run('h2', 'r1', DateTime.now()),
      ).writeSnapshot();
      final routines = _MemoryRoutineRepository();
      final steps = _MemoryStepRepository();
      final failing = _FailingHistoryRepository();

      await expectLater(
        BackupService(
          routineRepository: routines,
          stepRepository: steps,
          scheduleRepository: _MemoryScheduleRepository(),
          historyRepository: failing,
        ).restoreSnapshotIfEmpty(),
        throwsStateError,
      );
      expect(routines.saved, isEmpty);
      expect(steps.saved, isEmpty);
      expect(failing.saved, isEmpty);
    });

    test('manual commitImport without the flag imports no history', () async {
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        history: _MemoryHistoryRepository()
          ..saved['h1'] = run('h1', 'r1', DateTime.now()),
      ).writeSnapshot();
      final result = validateImport(snapshot().readAsBytesSync());
      expect(result.bundle!.history, hasLength(1));
      final history = _MemoryHistoryRepository();

      await serviceWith(history: history).commitImport(result.bundle!);

      expect(history.saved, isEmpty);
    });

    test(
      'second restore does not double history after routines deleted',
      () async {
        final now = DateTime.now();
        await serviceWith(
          history: _MemoryHistoryRepository()
            ..saved['h1'] = run('h1', 'gone', now)
            ..saved['h2'] = run(
              'h2',
              'gone',
              now.subtract(const Duration(days: 1)),
            ),
        ).writeSnapshot();
        final history = _MemoryHistoryRepository();
        final service = serviceWith(history: history);

        await service.restoreSnapshotIfEmpty();
        expect(history.saved, hasLength(2));
        await service.restoreSnapshotIfEmpty();
        expect(history.saved, hasLength(2));
      },
    );

    test('snapshot skips history the validator would reject', () async {
      final now = DateTime.now();
      final history = _MemoryHistoryRepository()
        ..saved['good'] = run('good', 'r1', now)
        ..saved['rev'] = HistoryEntry(
          id: 'rev',
          routineId: 'r1',
          startedAt: now,
          endedAt: now.subtract(const Duration(minutes: 5)),
          stepsCompleted: 1,
          totalTimeSecs: 10,
        )
        ..saved['long'] = run('long', 'r1', now, secs: 8 * 86400)
        ..saved['detail'] = run(
          'detail',
          'r1',
          now.subtract(const Duration(days: 1)),
          detail: 'x' * (kMaxHistoryDetailLength + 1),
        );
      await serviceWith(
        routines: _MemoryRoutineRepository()..save(routine('r1', 'Evening')),
        history: history,
      ).writeSnapshot();

      final result = validateImport(snapshot().readAsBytesSync());
      expect(result.ok, isTrue, reason: result.errors.join('; '));
      expect(result.bundle!.history, hasLength(2));
      expect(result.bundle!.history.last.detailJson, isNull);
    });

    test('corrupt snapshot is kept aside and does not throw', () async {
      snapshot()
        ..createSync(recursive: true)
        ..writeAsStringSync('{not json');
      final routines = _MemoryRoutineRepository();

      expect(await serviceWith(routines: routines).restoreSnapshotIfEmpty(), 0);
      expect(routines.saved, isEmpty);
      expect(
        File('${dir.path}/backup/flowly-routines.failed.json')
            .readAsStringSync(),
        '{not json',
      );
    });
  });

  test('export then import keeps the short-version flag', () async {
    final source = BackupService(
      routineRepository: _MemoryRoutineRepository()
        ..save(
          Routine(
            id: 'r1',
            name: 'Morning',
            color: '#0EA5A4',
            icon: 'sunny',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
            isTemplate: false,
          ),
        ),
      stepRepository: _MemoryStepRepository()
        ..save(
          const RoutineStep(
            id: 's1',
            routineId: 'r1',
            order: 0,
            title: 'Meditation',
            durationSecs: 360,
            notes: '',
            skipInShort: true,
          ),
        ),
      scheduleRepository: _MemoryScheduleRepository(),
      historyRepository: _MemoryHistoryRepository(),
    );
    final bytes = Uint8List.fromList(
      utf8.encode(jsonEncode(await source.buildExportMap())),
    );
    final result = validateImport(bytes);
    expect(result.ok, isTrue, reason: result.errors.join('; '));

    final steps = _MemoryStepRepository();
    await BackupService(
      routineRepository: _MemoryRoutineRepository(),
      stepRepository: steps,
      scheduleRepository: _MemoryScheduleRepository(),
      historyRepository: _MemoryHistoryRepository(),
    ).commitImport(result.bundle!);

    expect(steps.saved.values.single.skipInShort, isTrue);
  });
}
