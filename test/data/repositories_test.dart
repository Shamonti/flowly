import 'dart:io';

import 'package:flowly/data/local/hive_bootstrap.dart';
import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class FakeSecureKeyStore implements SecureKeyStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> readHiveKey() async => value;

  @override
  Future<void> writeHiveKey(String key) async {
    value = key;
    writes++;
  }
}

void main() {
  late Directory dir;
  late FakeSecureKeyStore keyStore;
  late FlowlyBoxes boxes;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('flowly_hive_test_');
    keyStore = FakeSecureKeyStore();
    boxes = await HiveBootstrap(keyStore: keyStore).init(path: dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'bootstrap generates one encrypted Hive key and records schema version',
    () async {
      expect(keyStore.value, isNotNull);
      expect(keyStore.writes, 1);
      expect(
        boxes.meta.get(HiveBootstrap.schemaVersionKey),
        HiveBootstrap.currentSchemaVersion,
      );

      await boxes.close();
      boxes = await HiveBootstrap(keyStore: keyStore).init(path: dir.path);

      expect(keyStore.writes, 1);
      expect(
        boxes.meta.get(HiveBootstrap.schemaVersionKey),
        HiveBootstrap.currentSchemaVersion,
      );
    },
  );

  test('routine repository saves, lists, gets, and deletes routines', () async {
    final repository = HiveRoutineRepository(boxes.routines);
    final now = DateTime.utc(2026);
    final routine = Routine(
      id: 'routine-1',
      name: 'Morning',
      color: '#0EA5A4',
      icon: 'sunny',
      createdAt: now,
      updatedAt: now,
      isTemplate: false,
    );

    await repository.save(routine);

    expect(await repository.get('routine-1'), isNotNull);
    expect(await repository.list(), hasLength(1));

    await repository.delete('routine-1');

    expect(await repository.get('routine-1'), isNull);
  });

  test('step repository lists routine steps by order', () async {
    final repository = HiveStepRepository(boxes.steps);

    await repository.save(
      const RoutineStep(
        id: 'step-2',
        routineId: 'routine-1',
        order: 2,
        title: 'Second',
        durationSecs: 60,
        notes: '',
      ),
    );
    await repository.save(
      const RoutineStep(
        id: 'step-1',
        routineId: 'routine-1',
        order: 1,
        title: 'First',
        durationSecs: 60,
        notes: '',
      ),
    );

    final steps = await repository.listByRoutine('routine-1');

    expect(steps.map((step) => step.id), ['step-1', 'step-2']);
  });

  test('step skipInShort and autoNext survive a Hive reopen', () async {
    await HiveStepRepository(boxes.steps).save(
      const RoutineStep(
        id: 'step-1',
        routineId: 'routine-1',
        order: 0,
        title: 'Meditation',
        durationSecs: 360,
        notes: '',
        skipInShort: true,
        autoNext: true,
      ),
    );
    // Reopen so the value really goes through the adapter, not the cache.
    await boxes.close();
    boxes = await HiveBootstrap(keyStore: keyStore).init(path: dir.path);

    final step = await HiveStepRepository(boxes.steps).get('step-1');
    expect(step!.skipInShort, isTrue);
    expect(step.autoNext, isTrue);
  });

  test(
    'history repository lists all completed sessions newest first',
    () async {
      final repository = HiveHistoryRepository(boxes.history);

      await repository.save(
        HistoryEntry(
          id: 'older',
          routineId: 'routine-1',
          startedAt: DateTime.utc(2026, 1, 1, 9),
          endedAt: DateTime.utc(2026, 1, 1, 9, 5),
          stepsCompleted: 1,
          totalTimeSecs: 300,
        ),
      );
      await repository.save(
        HistoryEntry(
          id: 'newer',
          routineId: 'routine-2',
          startedAt: DateTime.utc(2026, 1, 2, 9),
          endedAt: DateTime.utc(2026, 1, 2, 9, 10),
          stepsCompleted: 2,
          totalTimeSecs: 600,
        ),
      );

      expect((await repository.list()).map((entry) => entry.id), [
        'newer',
        'older',
      ]);
    },
  );
}
