import 'package:hive/hive.dart';

import '../models/routine_step.dart';

abstract class StepRepository {
  Future<List<RoutineStep>> listByRoutine(String routineId);
  Future<RoutineStep?> get(String id);
  Future<void> save(RoutineStep step);
  Future<void> delete(String id);
}

class HiveStepRepository implements StepRepository {
  const HiveStepRepository(this._box);

  final Box<RoutineStep> _box;

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async {
    final steps = _box.values
        .where((step) => step.routineId == routineId)
        .toList(growable: false);
    steps.sort((a, b) => a.order.compareTo(b.order));
    return steps;
  }

  @override
  Future<RoutineStep?> get(String id) async => _box.get(id);

  @override
  Future<void> save(RoutineStep step) => _box.put(step.id, step);

  @override
  Future<void> delete(String id) => _box.delete(id);
}
