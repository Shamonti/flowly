import 'dart:convert';
import 'dart:io';

import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/models/schedule.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/schedule_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/services/backup_service.dart';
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
