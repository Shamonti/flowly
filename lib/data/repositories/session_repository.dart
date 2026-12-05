import 'dart:convert';

import 'package:hive/hive.dart';

import '../../features/runner/runner_models.dart';

/// Persists the single active runner session so it survives process death.
abstract class SessionRepository {
  RunnerSession? load();
  Future<void> save(RunnerSession session);
  Future<void> clear();
}

class HiveSessionRepository implements SessionRepository {
  const HiveSessionRepository(this._box);

  static const _key = 'activeSession';

  final Box<dynamic> _box;

  @override
  RunnerSession? load() {
    final raw = _box.get(_key);
    if (raw is! String) return null;
    try {
      final json = (jsonDecode(raw) as Map).cast<String, Object?>();
      return RunnerSession.fromJson(json);
    } catch (_) {
      // Corrupt/old-shape session: drop it rather than crash the app.
      return null;
    }
  }

  @override
  Future<void> save(RunnerSession session) =>
      _box.put(_key, jsonEncode(session.toJson()));

  @override
  Future<void> clear() => _box.delete(_key);
}
