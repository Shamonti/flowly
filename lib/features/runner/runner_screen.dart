import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/soft_widgets.dart';
import '../../data/repositories/providers.dart';
import '../../services/runner_foreground_service.dart';
import '../../services/runner_notification_actions.dart';
import 'runner_models.dart';
import 'session_controller.dart';

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

class RunnerScreen extends ConsumerStatefulWidget {
  const RunnerScreen({
    super.key,
    required this.routineId,
    required this.routineName,
    this.autoStart = true,
  });

  final String routineId;
  final String routineName;
  final bool autoStart;

  @override
  ConsumerState<RunnerScreen> createState() => _RunnerScreenState();
}

class _RunnerScreenState extends ConsumerState<RunnerScreen> {
  Timer? _ticker;
  var _missingSteps = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      ref.read(sessionControllerProvider.notifier).tick();
      if (mounted) setState(() {});
    });
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onFirstFrame());
  }

  Future<void> _onFirstFrame() async {
    await _ensureSessionStarted();
    if (!mounted || !_isAndroid) return;
    // A notification button pressed while the main isolate was dead has no
    // live port to deliver to, so the task handler persisted it durably;
    // apply it now that we're attached again.
    final pending = await RunnerForegroundService.consumePendingAction();
    if (pending != null && mounted) _applyAction(pending);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    super.dispose();
  }

  Future<void> _ensureSessionStarted() async {
    final existing = ref.read(sessionControllerProvider);
    if (existing != null &&
        existing.routineId == widget.routineId &&
        existing.phase != RunnerPhase.completed) {
      // Restored or already running this routine: no start() call means no
      // ref.listen change event, so the FG notification needs an explicit
      // sync here to bind/update for the already-active state.
      unawaited(_syncForegroundService(null, existing));
      return;
    }
    if (!widget.autoStart) return;
    await _startSession();
  }

  Future<void> _startSession() async {
    final steps = await ref
        .read(stepRepositoryProvider)
        .listByRoutine(widget.routineId);
    if (!mounted) return;
    if (steps.isEmpty) {
      setState(() => _missingSteps = true);
      return;
    }
    setState(() => _missingSteps = false);
    ref
        .read(sessionControllerProvider.notifier)
        .start(
          widget.routineId,
          steps
              .map(
                (s) => RunnerStep(
                  stepId: s.id,
                  title: s.title,
                  durationSecs: s.durationSecs,
                  isBreak: s.isBreak,
                ),
              )
              .toList(),
        );
  }

  void _onTaskData(Object data) {
    if (data is! String) return;
    // Delivered live, so the durable fallback the task handler wrote isn't
    // needed; drop it so a later restart doesn't replay a stale action.
    unawaited(RunnerForegroundService.clearPendingAction());
    _applyAction(data);
  }

  void _applyAction(String id) {
    final notifier = ref.read(sessionControllerProvider.notifier);
    switch (id) {
      case RunnerNotificationActions.pause:
        notifier.pause();
      case RunnerNotificationActions.resume:
        notifier.resume();
      case RunnerNotificationActions.skip:
        notifier.skip();
    }
  }

  Future<void> _syncForegroundService(
    RunnerSession? previous,
    RunnerSession? next,
  ) async {
    if (!_isAndroid) return;
    if (next == null || next.phase == RunnerPhase.completed) {
      await RunnerForegroundService.stop();
      return;
    }
    final justStarted =
        previous == null || previous.routineId != next.routineId;
    if (justStarted && mounted) {
      await RunnerForegroundService.requestPermissionWithRationale(context);
    }
    final paused = next.phase == RunnerPhase.paused;
    await RunnerForegroundService.start(
      title: widget.routineName,
      text: paused
          ? '${next.currentStep.title} (paused)'
          : next.currentStep.title,
      paused: paused,
    );
  }

  Future<void> _confirmExit() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End session?'),
        content: const Text('Your progress on this run will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    ref.read(sessionControllerProvider.notifier).reset();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RunnerSession?>(sessionControllerProvider, (previous, next) {
      unawaited(_syncForegroundService(previous, next));
    });
    final session = ref.watch(sessionControllerProvider);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.routineName),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'End session',
            onPressed: _confirmExit,
          ),
        ),
        body: SafeArea(
          child: session == null
              ? _missingSteps
                    ? _MissingStepsView(
                        routineName: widget.routineName,
                        onEditLeave: () {
                          ref.read(sessionControllerProvider.notifier).reset();
                          Navigator.of(context).pop();
                        },
                      )
                    : widget.autoStart
                    ? const Center(child: CircularProgressIndicator())
                    : _StartPrompt(
                        routineName: widget.routineName,
                        onStart: _startSession,
                      )
              : _RunnerBody(
                  session: session,
                  onExit: () => Navigator.of(context).pop(),
                ),
        ),
      ),
    );
  }
}

class _RunnerBody extends ConsumerWidget {
  const _RunnerBody({required this.session, required this.onExit});

  final RunnerSession session;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(sessionControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final step = session.currentStep;
    final remaining = session.remainingSecsAt(now);
    final paused = session.phase == RunnerPhase.paused;
    final completed = session.phase == RunnerPhase.completed;
    final stepProgress = step.durationSecs <= 0
        ? 0.0
        : 1.0 - (remaining / step.durationSecs);
    final nextTitle = session.isLastStep
        ? null
        : session.steps[session.currentIndex + 1].title;
    final routineLeft = completed
        ? 0
        : remaining +
              session.steps
                  .skip(session.currentIndex + 1)
                  .fold<int>(0, (sum, s) => sum + s.durationSecs);
    final elapsed =
        ((completed ? session.stepEndsAtMs : now.millisecondsSinceEpoch) -
            session.startedAtMs) ~/
        1000;
    // Ring shrinks on short screens so controls never get pushed off.
    final ringSize = (MediaQuery.sizeOf(context).height * 0.32).clamp(
      170.0,
      260.0,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Center(
            child: Opacity(
              opacity: paused ? 0.55 : 1,
              child: ProgressRing(
                value: completed ? 1 : stepProgress,
                size: ringSize,
                strokeWidth: 14,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatDuration(remaining),
                      style: theme.textTheme.displayMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      completed
                          ? 'Complete'
                          : paused
                          ? 'Paused'
                          : 'remaining',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: paused
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontWeight: paused ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (step.isBreak)
            Center(
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Break',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            !completed && nextTitle != null
                ? 'Next up: $nextTitle'
                : 'Last step',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.format_list_numbered_rounded,
                  color: scheme.primary,
                  value: '${session.currentIndex + 1}/${session.steps.length}',
                  label: 'Step',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatTile(
                  icon: Icons.hourglass_bottom_rounded,
                  color: const Color(0xFFF2706B),
                  value: _formatDuration(routineLeft),
                  label: 'Routine left',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatTile(
                  icon: Icons.timer_outlined,
                  color: const Color(0xFF22B07D),
                  value: _formatDuration(elapsed.clamp(0, 359999)),
                  label: 'Elapsed',
                ),
              ),
            ],
          ),
          const Spacer(),
          if (completed)
            FilledButton(onPressed: onExit, child: const Text('Done'))
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: notifier.skip,
                    child: Text(session.isLastStep ? 'Finish' : 'Skip step'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: paused ? notifier.resume : notifier.pause,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          paused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                        ),
                        const SizedBox(width: 6),
                        Text(paused ? 'Resume' : 'Pause'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StartPrompt extends StatelessWidget {
  const _StartPrompt({required this.routineName, required this.onStart});

  final String routineName;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.self_improvement, size: 64, color: scheme.primary),
            const SizedBox(height: 20),
            Text(
              routineName,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              'Reminder is ready. Start when you can give this one block of focus.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onStart,
                child: const Text('Start routine'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MissingStepsView extends StatelessWidget {
  const _MissingStepsView({
    required this.routineName,
    required this.onEditLeave,
  });

  final String routineName;
  final VoidCallback onEditLeave;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.playlist_add, size: 64, color: scheme.primary),
            const SizedBox(height: 20),
            Text(
              'No steps in $routineName',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              'Add at least one timed step, then start again.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onEditLeave,
                child: const Text('Back to routines'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDuration(int totalSecs) {
  final minutes = totalSecs ~/ 60;
  final seconds = totalSecs % 60;
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
