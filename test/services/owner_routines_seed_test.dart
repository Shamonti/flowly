import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/models/schedule.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/schedule_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/services/owner_routines_seed.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_settings_repository.dart';

void main() {
  late _Routines routines;
  late _Steps steps;
  late _Schedules schedules;
  late MemorySettingsRepository settings;

  setUp(() {
    routines = _Routines();
    steps = _Steps();
    schedules = _Schedules();
    settings = MemorySettingsRepository();
  });

  Future<void> seed() => seedOwnerRoutines(
    routines: routines,
    steps: steps,
    schedules: schedules,
    settings: settings,
  );

  Routine named(String name) =>
      routines.items.values.singleWhere((r) => r.name == name);

  test('adds Morning Routine and Night Ritual exactly as shared', () async {
    await seed();

    final morning = await steps.listByRoutine(named('Morning Routine').id);
    final night = await steps.listByRoutine(named('Night Ritual').id);
    expect(morning, hasLength(10));
    expect(night, hasLength(17));
    int total(List<RoutineStep> s) =>
        s.fold(0, (sum, step) => sum + step.durationSecs);
    expect(total(morning), 4955); // 1h 22m 35s
    expect(total(night), 10230); // 2h 50m 30s
    expect(morning.first.title, 'Have warm water');
    expect(night.last.title, 'Reading');
    expect(
      [for (final s in morning) if (s.skipInShort) s.order],
      [1, 2, 3],
    );
    expect(night.any((s) => s.skipInShort), isFalse);

    final times = {
      for (final s in schedules.items.values)
        routines.items[s.routineId]!.name: (s.timeOfDay, s.repeatPattern),
    };
    expect(times, {
      'Morning Routine': ('07:10', 'daily'),
      'Night Ritual': ('20:00', 'daily'),
    });
    expect(schedules.items.values.every((s) => s.active && !s.alarm), isTrue);
  });

  test('runs once', () async {
    await seed();
    await seed();
    expect(routines.items, hasLength(2));
    expect(steps.items, hasLength(27));
    expect(schedules.items, hasLength(2));
  });

  test('skips a routine whose name already exists', () async {
    await routines.save(
      Routine(
        id: 'mine',
        name: 'morning routine',
        color: '#0EA5A4',
        icon: 'sunny',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        isTemplate: false,
      ),
    );
    await seed();
    expect(routines.items.values.map((r) => r.name), {
      'morning routine',
      'Night Ritual',
    });
    expect(await steps.listByRoutine('mine'), isEmpty);
  });
}

class _Routines implements RoutineRepository {
  final items = <String, Routine>{};

  @override
  Future<List<Routine>> list() async => items.values.toList();

  @override
  Future<Routine?> get(String id) async => items[id];

  @override
  Future<void> save(Routine routine) async => items[routine.id] = routine;

  @override
  Future<void> delete(String id) async => items.remove(id);
}

class _Steps implements StepRepository {
  final items = <String, RoutineStep>{};

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async =>
      items.values.where((s) => s.routineId == routineId).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  @override
  Future<RoutineStep?> get(String id) async => items[id];

  @override
  Future<void> save(RoutineStep step) async => items[step.id] = step;

  @override
  Future<void> delete(String id) async => items.remove(id);
}

class _Schedules implements ScheduleRepository {
  final items = <String, Schedule>{};

  @override
  Future<List<Schedule>> listByRoutine(String routineId) async =>
      items.values.where((s) => s.routineId == routineId).toList();

  @override
  Future<List<Schedule>> listActive() async =>
      items.values.where((s) => s.active).toList();

  @override
  Future<List<Schedule>> listAll() async => items.values.toList();

  @override
  Future<Schedule?> get(String id) async => items[id];

  @override
  Future<void> save(Schedule schedule) async => items[schedule.id] = schedule;

  @override
  Future<void> delete(String id) async => items.remove(id);
}
