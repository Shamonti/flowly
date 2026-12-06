import 'dart:convert';
import 'dart:io';

import 'package:flowly/data/models/routine.dart';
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
    }) => BackupService(
      routineRepository: routines ?? _MemoryRoutineRepository(),
      stepRepository: steps ?? _MemoryStepRepository(),
      scheduleRepository: schedules ?? _MemoryScheduleRepository(),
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
    ).commitImport(result.bundle!);

    expect(steps.saved.values.single.skipInShort, isTrue);
  });
}
