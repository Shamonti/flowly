import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'data/repositories/providers.dart';
import 'features/routines/routine_list_screen.dart';
import 'features/runner/runner_models.dart';
import 'features/runner/runner_screen.dart';
import 'features/runner/session_controller.dart';
import 'features/settings/settings_controller.dart';
import 'services/backup_service.dart';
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
      ).writeSnapshot();
    } catch (_) {
      // Best effort: the previous snapshot stays in place for Auto Backup.
    }
  }

  void _openPendingReminder() {
    final id = reminderRoutineRequests.value;
    if (id == null) return;
    reminderRoutineRequests.value = null;
    _openReminder(id);
  }

  Future<void> _openReminder(String routineId) async {
    final routine = await ref.read(routineRepositoryProvider).get(routineId);
    final navigator = reminderNavigatorKey.currentState;
    if (routine == null || navigator == null) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => RunnerScreen(
          routineId: routine.id,
          routineName: routine.name,
          autoStart: false,
          autoNext: routine.autoNext,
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
class _StartupScreen extends ConsumerWidget {
  const _StartupScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    if (session == null || session.phase == RunnerPhase.completed) {
      return const RoutineListScreen();
    }
    return FutureBuilder(
      future: ref.read(routineRepositoryProvider).get(session.routineId),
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
        return RunnerScreen(
          routineId: routine.id,
          routineName: routine.name,
          autoNext: routine.autoNext,
        );
      },
    );
  }
}
