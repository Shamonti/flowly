import 'package:hive/hive.dart';

import '../models/schedule.dart';

abstract class ScheduleRepository {
  Future<List<Schedule>> listByRoutine(String routineId);
  Future<List<Schedule>> listActive();
  Future<List<Schedule>> listAll();
  Future<Schedule?> get(String id);
  Future<void> save(Schedule schedule);
  Future<void> delete(String id);
}

class HiveScheduleRepository implements ScheduleRepository {
  const HiveScheduleRepository(this._box);

  final Box<Schedule> _box;

  @override
  Future<List<Schedule>> listByRoutine(String routineId) async => _box.values
      .where((schedule) => schedule.routineId == routineId)
      .toList(growable: false);

  @override
  Future<List<Schedule>> listActive() async =>
      _box.values.where((schedule) => schedule.active).toList(growable: false);

  @override
  Future<List<Schedule>> listAll() async => _box.values.toList(growable: false);

  @override
  Future<Schedule?> get(String id) async => _box.get(id);

  @override
  Future<void> save(Schedule schedule) => _box.put(schedule.id, schedule);

  @override
  Future<void> delete(String id) => _box.delete(id);
}
