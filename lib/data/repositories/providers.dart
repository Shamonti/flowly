import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local/hive_bootstrap.dart';
import 'history_repository.dart';
import 'routine_repository.dart';
import 'schedule_repository.dart';
import 'session_repository.dart';
import 'settings_repository.dart';
import 'step_repository.dart';

final flowlyBoxesProvider = Provider<FlowlyBoxes>(
  (ref) => throw StateError('Flowly boxes have not been initialized.'),
);

final routineRepositoryProvider = Provider<RoutineRepository>(
  (ref) => HiveRoutineRepository(ref.watch(flowlyBoxesProvider).routines),
);

final stepRepositoryProvider = Provider<StepRepository>(
  (ref) => HiveStepRepository(ref.watch(flowlyBoxesProvider).steps),
);

final scheduleRepositoryProvider = Provider<ScheduleRepository>(
  (ref) => HiveScheduleRepository(ref.watch(flowlyBoxesProvider).schedules),
);

final historyRepositoryProvider = Provider<HistoryRepository>(
  (ref) => HiveHistoryRepository(ref.watch(flowlyBoxesProvider).history),
);

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => HiveSessionRepository(ref.watch(flowlyBoxesProvider).meta),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => HiveSettingsRepository(ref.watch(flowlyBoxesProvider).meta),
);
