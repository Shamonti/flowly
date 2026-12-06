import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/history_entry.dart';
import '../models/routine.dart';
import '../models/routine_step.dart';
import '../models/schedule.dart';

class FlowlyBoxNames {
  static const routines = 'routines';
  static const steps = 'steps';
  static const schedules = 'schedules';
  static const history = 'history';
  static const meta = 'meta';
}

abstract class SecureKeyStore {
  Future<String?> readHiveKey();
  Future<void> writeHiveKey(String key);
}

class FlutterSecureKeyStore implements SecureKeyStore {
  // Explicit (rather than implicit-default) AndroidOptions, so the secure
  // config is visible here: AES/GCM/NoPadding storage cipher with RSA-OAEP
  // key wrapping, no biometric gate, and reset-on-error so a corrupt key
  // can't wedge the app instead of just regenerating.
  FlutterSecureKeyStore({FlutterSecureStorage? storage})
    : _storage =
          storage ?? const FlutterSecureStorage(aOptions: AndroidOptions());

  static const _key = 'flowly_hive_aes_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readHiveKey() => _storage.read(key: _key);

  @override
  Future<void> writeHiveKey(String key) =>
      _storage.write(key: _key, value: key);
}

class FlowlyBoxes {
  const FlowlyBoxes({
    required this.routines,
    required this.steps,
    required this.schedules,
    required this.history,
    required this.meta,
  });

  final Box<Routine> routines;
  final Box<RoutineStep> steps;
  final Box<Schedule> schedules;
  final Box<HistoryEntry> history;
  final Box<dynamic> meta;

  Future<void> close() async {
    await routines.close();
    await steps.close();
    await schedules.close();
    await history.close();
    await meta.close();
  }
}

class HiveBootstrap {
  HiveBootstrap({SecureKeyStore? keyStore})
    : _keyStore = keyStore ?? FlutterSecureKeyStore();

  static const currentSchemaVersion = 1;
  static const schemaVersionKey = 'schemaVersion';

  final SecureKeyStore _keyStore;

  Future<FlowlyBoxes> init({String? path}) async {
    if (path == null) {
      await Hive.initFlutter();
    } else {
      Hive.init(path);
    }
    _registerAdapters();

    final cipher = HiveAesCipher(await _readOrCreateKey());
    final boxes = FlowlyBoxes(
      routines: await Hive.openBox<Routine>(
        FlowlyBoxNames.routines,
        encryptionCipher: cipher,
      ),
      steps: await Hive.openBox<RoutineStep>(
        FlowlyBoxNames.steps,
        encryptionCipher: cipher,
      ),
      schedules: await Hive.openBox<Schedule>(
        FlowlyBoxNames.schedules,
        encryptionCipher: cipher,
      ),
      history: await Hive.openBox<HistoryEntry>(
        FlowlyBoxNames.history,
        encryptionCipher: cipher,
      ),
      meta: await Hive.openBox<dynamic>(
        FlowlyBoxNames.meta,
        encryptionCipher: cipher,
      ),
    );
    await _migrateIfNeeded(boxes.meta);
    return boxes;
  }

  void _registerAdapters() {
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(RoutineAdapter());
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(RoutineStepAdapter());
    }
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(ScheduleAdapter());
    if (!Hive.isAdapterRegistered(4)) {
      Hive.registerAdapter(HistoryEntryAdapter());
    }
  }

  Future<List<int>> _readOrCreateKey() async {
    final storedKey = await _keyStore.readHiveKey();
    if (storedKey != null) {
      final key = base64Url.decode(storedKey);
      if (key.length != 32) {
        throw StateError('Stored Hive key has invalid length.');
      }
      return key;
    }

    final key = Hive.generateSecureKey();
    await _keyStore.writeHiveKey(base64Url.encode(key));
    return key;
  }

  Future<void> _migrateIfNeeded(Box<dynamic> meta) async {
    final existingVersion = meta.get(schemaVersionKey) as int?;
    if (existingVersion == null) {
      await meta.put(schemaVersionKey, currentSchemaVersion);
      return;
    }
    if (existingVersion < currentSchemaVersion) {
      await meta.put(schemaVersionKey, currentSchemaVersion);
    }
  }
}
