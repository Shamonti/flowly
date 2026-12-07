import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'data/models/routine.dart';
import 'data/repositories/providers.dart';
import 'features/routines/routine_list_screen.dart';
import 'features/runner/runner_models.dart';
import 'features/runner/runner_screen.dart';
import 'features/runner/session_controller.dart';
import 'features/settings/settings_controller.dart';
import 'services/backup_service.dart';
import 'services/noise_player.dart';
import 'services/schedule_reminder_service.dart';

class FlowlyApp extends ConsumerStatefulWidget {
  const FlowlyApp({super.key, this.initialReminderRoutineId});

  final String? initialReminderRoutineId;

  @override
  ConsumerState<FlowlyApp> createState() => _FlowlyAppState();
}

class _FlowlyAppState extends ConsumerState<FlowlyApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Every edit session ends with the app hidden, so this keeps the Auto
    // Backup snapshot current without hooking each repository save.
    _lifecycle = AppLifecycleListener(onHide: _writeBackupSnapshot);
    reminderRoutineRequests.addListener(_openPendingReminder);
    // Rain is app-level, not per runner screen: two runners can be alive at
    // once, and a per-screen player kept playing after the other one paused.
    ref.listenManual(
      sessionControllerProvider,
      (_, _) => _syncNoise(),
      fireImmediately: true,
    );
    ref.listenManual(backgroundNoiseProvider, (_, _) => _syncNoise());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = widget.initialReminderRoutineId;
      if (id != null) {
        if (reminderRoutineRequests.value == id) {
          reminderRoutineRequests.value = null;
        }
        _openReminder(id);
      }
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    reminderRoutineRequests.removeListener(_openPendingReminder);
    super.dispose();
  }

  Future<void> _writeBackupSnapshot() async {
    try {
      await BackupService(
        routineRepository: ref.read(routineRepositoryProvider),
        stepRepository: ref.read(stepRepositoryProvider),
        scheduleRepository: ref.read(scheduleRepositoryProvider),
        historyRepository: ref.read(historyRepositoryProvider),
      ).writeSnapshot();
    } catch (_) {
      // Best effort: the previous snapshot stays in place for Auto Backup.
    }
  }

  /// Last command sent, so the 1 s session ticks don't re-send it.
  bool? _noisePlaying;

  void _syncNoise() {
    final session = ref.read(sessionControllerProvider);
    final noise = ref.read(noisePlayerProvider);
    if (session == null || session.phase == RunnerPhase.completed) {
      if (_noisePlaying != null) unawaited(noise.stop());
      _noisePlaying = null;
      return;
    }
    final play =
        ref.read(backgroundNoiseProvider) &&
        session.phase == RunnerPhase.running;
    if (play == _noisePlaying) return;
    _noisePlaying = play;
    unawaited(noise.setPlaying(play));
  }

  void _openPendingReminder() {
    final id = reminderRoutineRequests.value;
    if (id == null) return;
    reminderRoutineRequests.value = null;
    _openReminder(id);
  }

  Future<void> _openReminder(String routineId) async {
    // Only one run at a time: a reminder for another routine opens the one
    // that is running, instead of its timer under the wrong title.
    final active = ref.read(sessionControllerProvider);
    if (active != null && active.phase != RunnerPhase.completed) {
      routineId = active.routineId;
    }
    final routine = await ref.read(routineRepositoryProvider).get(routineId);
    final navigator = reminderNavigatorKey.currentState;
    if (routine == null || navigator == null) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => RunnerScreen(
          routineId: routine.id,
          routineName: routine.name,
          autoStart: false,
        ),
      ),
    );
    ref.invalidate(historyEntriesProvider);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: reminderNavigatorKey,
      title: 'Flowly',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      home: const _StartupScreen(),
    );
  }
}

/// Routes straight back into the active runner session on app start, so a
/// session that survived a kill (foreground service alive, app process
/// dead) reopens the timer instead of stranding the user on the routine
/// list with a notification that controls a screen they can't see.
class _StartupScreen extends ConsumerStatefulWidget {
  const _StartupScreen();

  @override
  ConsumerState<_StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends ConsumerState<_StartupScreen> {
  String? _routineId;
  Future<Routine?>? _routine;

  @override
  Widget build(BuildContext context) {
    // Rebuild only when the active routine changes, not on every pause,
    // skip or tick: a new future here remounted the runner each time.
    final routineId = ref.watch(
      sessionControllerProvider.select(
        (s) =>
            s == null || s.phase == RunnerPhase.completed ? null : s.routineId,
      ),
    );
    if (routineId == null) {
      _routineId = null;
      _routine = null;
      return const RoutineListScreen();
    }
    if (routineId != _routineId) {
      _routineId = routineId;
      _routine = ref.read(routineRepositoryProvider).get(routineId);
    }
    return FutureBuilder(
      future: _routine,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final routine = snapshot.data;
        if (routine == null) {
          // Stored session points at a routine that no longer exists.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(sessionControllerProvider.notifier).reset();
          });
          return const RoutineListScreen();
        }
        return RunnerScreen(routineId: routine.id, routineName: routine.name);
      },
    );
  }
}
