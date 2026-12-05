import 'package:hive/hive.dart';

import '../models/history_entry.dart';

abstract class HistoryRepository {
  Future<List<HistoryEntry>> list();
  Future<List<HistoryEntry>> listByRoutine(String routineId);
  Future<void> save(HistoryEntry entry);
  Future<void> delete(String id);
}

class HiveHistoryRepository implements HistoryRepository {
  const HiveHistoryRepository(this._box);

  final Box<HistoryEntry> _box;

  @override
  Future<List<HistoryEntry>> list() async => _sorted(_box.values);

  @override
  Future<List<HistoryEntry>> listByRoutine(String routineId) async {
    return _sorted(_box.values.where((entry) => entry.routineId == routineId));
  }

  List<HistoryEntry> _sorted(Iterable<HistoryEntry> source) {
    final entries = source.toList(growable: false);
    entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return entries;
  }

  @override
  Future<void> save(HistoryEntry entry) => _box.put(entry.id, entry);

  @override
  Future<void> delete(String id) => _box.delete(id);
}
