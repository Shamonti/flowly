import 'package:hive/hive.dart';

import '../models/routine.dart';

abstract class RoutineRepository {
  Future<List<Routine>> list();
  Future<Routine?> get(String id);
  Future<void> save(Routine routine);
  Future<void> delete(String id);
}

class HiveRoutineRepository implements RoutineRepository {
  const HiveRoutineRepository(this._box);

  final Box<Routine> _box;

  @override
  Future<List<Routine>> list() async => _box.values.toList(growable: false);

  @override
  Future<Routine?> get(String id) async => _box.get(id);

  @override
  Future<void> save(Routine routine) => _box.put(routine.id, routine);

  @override
  Future<void> delete(String id) => _box.delete(id);
}
