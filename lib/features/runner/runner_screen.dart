import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../core/widgets/soft_widgets.dart';
import '../../data/models/routine_step.dart';
import '../../data/repositories/providers.dart';
import '../../services/media_store.dart';
import '../../services/voice_guide.dart';
import '../settings/settings_controller.dart';
import '../../services/runner_foreground_service.dart';
import '../../services/runner_notification_actions.dart';
import '../../services/schedule_reminder_service.dart';
import 'runner_models.dart';
import 'session_controller.dart';

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

/// A step left running past its time is re-alerted at these overtime marks.
const kOvertimeMarksSecs = [60, 300, 600];

/// How many overtime marks have passed (0 = just hit zero).
int overtimeMark(int overtimeSecs) =>
    kOvertimeMarksSecs.where((m) => m <= overtimeSecs).length;

class RunnerScreen extends ConsumerStatefulWidget {
  const RunnerScreen({
    super.key,
    required this.routineId,
    required this.routineName,
    this.autoStart = true,
    this.onlyStepIds,
  });

  final String routineId;
  final String routineName;
  final bool autoStart;

  /// Short-version run: only these steps, picked for this run. Null runs all.
  final Set<String>? onlyStepIds;

  @override
  ConsumerState<RunnerScreen> createState() => _RunnerScreenState();
}

class _RunnerScreenState extends ConsumerState<RunnerScreen> {
  Timer? _ticker;
  var _missingSteps = false;
  VoiceGuide? _voice;

  /// Set while the breathing warm-up plays; the run starts after it.
  List<RoutineStep>? _introSteps;

  /// Identifies the step whose time's-up alert already fired, so it fires
  /// once per step (again after the time is changed, or in a new run).
  String? _alertedKey;

  /// Two runners can be alive at once (one pushed from a card, one swapped
  /// in by the startup screen underneath). Only the newest one acts on
  /// notification buttons, alerts and audio, so a Done isn't applied twice.
  static _RunnerScreenState? _owner;
  bool get _isOwner => identical(_owner, this);

  @override
  void initState() {
    super.initState();
    _owner = this;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      ref.read(sessionControllerProvider.notifier).tick();
      _checkTimeUp();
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
    if (_isOwner) _owner = null;
    _ticker?.cancel();
    unawaited(_voice?.stop());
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
      _syncNudges(null, existing);
      return;
    }
    if (!widget.autoStart) return;
    await _startSession();
  }

  Future<void> _startSession() async {
    var steps = await ref
        .read(stepRepositoryProvider)
        .listByRoutine(widget.routineId);
    final only = widget.onlyStepIds;
    if (only != null) {
      steps = steps.where((s) => only.contains(s.id)).toList();
    }
    if (!mounted) return;
    if (steps.isEmpty) {
      setState(() => _missingSteps = true);
      return;
    }
    setState(() => _missingSteps = false);
    if (ref.read(breathingIntroProvider)) {
      setState(() => _introSteps = steps);
      return;
    }
    _begin(steps);
  }

  void _begin(List<RoutineStep> steps) {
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
                  notes: s.notes,
                  imagePath: s.imagePath,
                  autoNext: s.autoNext,
                ),
              )
              .toList(),
        );
  }

  void _checkTimeUp() {
    final session = ref.read(sessionControllerProvider);
    if (!_isOwner ||
        session == null ||
        session.phase != RunnerPhase.running ||
        !session.isTimeUpAt(ref.read(clockProvider).now())) {
      return;
    }
    // Alerts at time's up and +1/+5/+10 min (paused runs never get here).
    final mark = overtimeMark(
      session.overtimeSecsAt(ref.read(clockProvider).now()),
    );
    final key =
        '${session.startedAtMs}:${session.currentIndex}:'
        '${session.currentStep.durationSecs}:'
        '$mark';
    if (key == _alertedKey) return;
    _alertedKey = key;
    _alertTimeUp(session, nudge: mark == 0);
  }

  /// Spoken alert (follows the mute setting), "time's up" in the timer
  /// notification, and a heads-up nudge that sounds even when muted. Also
  /// what "Notify again" calls.
  void _alertTimeUp(RunnerSession session, {bool nudge = true}) {
    final voice = ref.read(voiceGuideProvider);
    _voice = voice;
    unawaited(voice.timeUp(session.currentStep));
    unawaited(_syncForegroundService(session, session));
    // Marks 1-3 get their heads-up from the scheduled notifications.
    if (!nudge) return;
    final overMins =
        session.overtimeSecsAt(ref.read(clockProvider).now()) ~/ 60;
    unawaited(
      ReminderScheduler.showNudge(
        widget.routineName,
        overMins == 0
            ? "${session.currentStep.title} · time's up"
            : '${session.currentStep.title} · $overMins min over',
      ),
    );
  }

  /// Voice on each new step; the overtime nudge goes once the step changes.
  void _onSessionAudio(RunnerSession? previous, RunnerSession? next) {
    if (!_isOwner) return;
    final newStep =
        next == null ||
        previous == null ||
        next.phase == RunnerPhase.completed ||
        previous.phase == RunnerPhase.completed ||
        previous.currentIndex != next.currentIndex;
    if (!newStep) return;
    unawaited(ReminderScheduler.cancelNudge());
    if (next != null && next.phase == RunnerPhase.running) {
      final voice = ref.read(voiceGuideProvider);
      _voice = voice;
      unawaited(voice.announce(next.currentStep));
    }
  }

  /// Schedules the +1/+5/+10 overtime notifications for the running step.
  void _syncNudges(RunnerSession? previous, RunnerSession? next) {
    if (!_isOwner) return;
    if (next == null ||
        next.phase != RunnerPhase.running ||
        next.currentStep.autoNext) {
      if (previous != null) unawaited(ReminderScheduler.cancelNudge());
      return;
    }
    if (previous != null &&
        previous.phase == next.phase &&
        previous.startedAtMs == next.startedAtMs &&
        previous.currentIndex == next.currentIndex &&
        previous.stepEndsAtMs == next.stepEndsAtMs) {
      return;
    }
    unawaited(() async {
      await ReminderScheduler.cancelNudge();
      await ReminderScheduler.scheduleOvertimeNudges(
        widget.routineName,
        next.currentStep.title,
        DateTime.fromMillisecondsSinceEpoch(next.stepEndsAtMs),
        kOvertimeMarksSecs,
      );
    }());
  }

  void _onTaskData(Object data) {
    if (data is! String || !_isOwner) return;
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
      case RunnerNotificationActions.done:
        notifier.markDone();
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
          : next.isTimeUpAt(ref.read(clockProvider).now())
          ? "${next.currentStep.title} · time's up"
          : next.currentStep.title,
      paused: paused,
    );
  }

  /// Set while the end-session dialog is up (X button and back both open it).
  var _exiting = false;

  Future<void> _confirmExit() async {
    final session = ref.read(sessionControllerProvider);
    if (session == null || session.phase == RunnerPhase.completed) {
      // Nothing to lose: not started yet, or already saved to history.
      _leave();
      return;
    }
    if (_exiting) return;
    _exiting = true;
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
    _exiting = false;
    if (confirmed != true || !mounted) return;
    ref.read(sessionControllerProvider.notifier).reset();
    _leave();
  }

  /// A restored runner is the app's root page (the startup screen swaps it
  /// in); popping that leaves a black screen, and the reset already shows
  /// the routine list in its place.
  void _leave() {
    if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RunnerSession?>(sessionControllerProvider, (previous, next) {
      unawaited(_syncForegroundService(previous, next));
      _onSessionAudio(previous, next);
      _syncNudges(previous, next);
    });
    final session = ref.watch(sessionControllerProvider);

    return PopScope(
      canPop: session == null || session.phase == RunnerPhase.completed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _RunnerHeader(
                title: widget.routineName,
                subtitle:
                    session == null || session.phase == RunnerPhase.completed
                    ? _todayLabel()
                    : 'Step ${session.currentIndex + 1} of ${session.steps.length}',
                onClose: _confirmExit,
                onSkip:
                    session == null || session.phase == RunnerPhase.completed
                    ? null
                    : () => skipWithUndo(context, ref),
                onMoveToEnd:
                    session == null ||
                        session.phase == RunnerPhase.completed ||
                        session.isLastStep
                    ? null
                    : () => ref
                          .read(sessionControllerProvider.notifier)
                          .moveCurrentToEnd(),
              ),
              Expanded(child: _content(session)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(RunnerSession? session) {
    return session == null && _introSteps != null
        ? _BreathingIntro(
            onDone: () {
              final steps = _introSteps!;
              setState(() => _introSteps = null);
              _begin(steps);
            },
          )
        : session == null
        ? _missingSteps
              ? _MissingStepsView(
                  routineName: widget.routineName,
                  onEditLeave: () {
                    ref.read(sessionControllerProvider.notifier).reset();
                    _leave();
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
            onNotifyAgain: () => _alertTimeUp(session),
          );
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _todayLabel() {
  final now = DateTime.now();
  return '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}';
}

/// Raised close / more buttons around a centred title and subtitle.
class _RunnerHeader extends StatelessWidget {
  const _RunnerHeader({
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.onSkip,
    required this.onMoveToEnd,
  });

  final String title;
  final String subtitle;
  final VoidCallback onClose;
  final VoidCallback? onSkip;
  final VoidCallback? onMoveToEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          NeuIconButton(
            icon: Icons.close_rounded,
            tooltip: 'End session',
            onPressed: onClose,
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Card(
            shape: NeuBorder.of(context, radius: 16, depth: 8),
            child: SizedBox.square(
              dimension: 48,
              child: PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (value) {
                  if (value == 'skip') onSkip?.call();
                  if (value == 'later') onMoveToEnd?.call();
                  if (value == 'end') onClose();
                },
                itemBuilder: (context) => [
                  if (onSkip != null)
                    const PopupMenuItem(
                      value: 'skip',
                      child: Text('Skip this step'),
                    ),
                  if (onMoveToEnd != null)
                    const PopupMenuItem(
                      value: 'later',
                      child: Text('Move to end'),
                    ),
                  const PopupMenuItem(value: 'end', child: Text('End session')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RunnerBody extends ConsumerWidget {
  const _RunnerBody({
    required this.session,
    required this.onExit,
    required this.onNotifyAgain,
  });

  final RunnerSession session;
  final VoidCallback onExit;
  final VoidCallback onNotifyAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (session.phase == RunnerPhase.completed) {
      return _CompletedView(session: session, onExit: onExit);
    }
    final notifier = ref.read(sessionControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = ref.read(clockProvider).now();
    final step = session.currentStep;
    final remaining = session.remainingSecsAt(now);
    final overtime = session.overtimeSecsAt(now);
    final timeUp = session.isTimeUpAt(now);
    final paused = session.phase == RunnerPhase.paused;
    final stepProgress = step.durationSecs <= 0
        ? 0.0
        : 1.0 - (remaining / step.durationSecs);
    final nextTitle = session.isLastStep
        ? null
        : session.steps[session.currentIndex + 1].title;
    final routineLeft =
        remaining +
        session.steps
            .skip(session.currentIndex + 1)
            .fold<int>(0, (sum, s) => sum + s.durationSecs);
    final elapsed = (now.millisecondsSinceEpoch - session.startedAtMs) ~/ 1000;
    final image = step.imagePath == null
        ? null
        : ref.watch(mediaStoreProvider).asData?.value.resolve(step.imagePath!);
    // Ring shrinks on short screens so controls never get pushed off.
    final ringSize = (MediaQuery.sizeOf(context).height * 0.30).clamp(
      160.0,
      300.0,
    );

    void skip() => skipWithUndo(context, ref);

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
                value: stepProgress,
                size: ringSize,
                strokeWidth: 14,
                dotted: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (image != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: ClipOval(
                          child: Image.file(
                            image,
                            width: ringSize * 0.22,
                            height: ringSize * 0.22,
                            fit: BoxFit.cover,
                            semanticLabel: step.title,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    Text(
                      timeUp
                          ? '+${_formatDuration(overtime)}'
                          : _formatDuration(remaining),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        color: timeUp ? scheme.error : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      paused
                          ? 'Paused'
                          : timeUp
                          ? "Time's up"
                          : 'remaining',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: paused
                            ? scheme.primary
                            : timeUp
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                        fontWeight: paused || timeUp ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: timeUp
                ? ActionChip(
                    avatar: const Icon(
                      Icons.notifications_active_outlined,
                      size: 18,
                    ),
                    label: const Text('Notify again'),
                    onPressed: onNotifyAgain,
                  )
                : _TimeAdjustChip(
                    label: _shortDuration(step.durationSecs),
                    onMinus: () => notifier.adjustTime(-60),
                    onPlus: () => notifier.adjustTime(60),
                  ),
          ),
          const SizedBox(height: 12),
          if (step.isBreak)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TagPill(label: 'Break', color: scheme.primary),
              ),
            ),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (step.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              step.notes,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 4),
          Text(
            nextTitle != null ? 'Next up: $nextTitle' : 'Last step',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.format_list_numbered_rounded,
                  color: scheme.primary,
                  value: '${session.currentIndex + 1}/${session.steps.length}',
                  label: 'Step',
                  inline: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatTile(
                  icon: Icons.hourglass_bottom_rounded,
                  color: const Color(0xFFF2706B),
                  value: _formatDuration(routineLeft),
                  label: 'Left',
                  inline: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatTile(
                  icon: Icons.timer_outlined,
                  color: const Color(0xFF22B07D),
                  value: _formatDuration(elapsed.clamp(0, 359999)),
                  label: 'Elapsed',
                  inline: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Live estimate: slides later while paused or in overtime.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'Ends at ${TimeOfDay.fromDateTime(now.add(Duration(seconds: routineLeft))).format(context)}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (session.steps.length - session.currentIndex - 1 >= 2) ...[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () async {
                    final ids = await showModalBottomSheet<List<String>>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => _RearrangeSheet(
                        steps: session.steps
                            .skip(session.currentIndex + 1)
                            .toList(),
                      ),
                    );
                    if (ids != null) notifier.rearrange(ids);
                  },
                  child: const Text('Rearrange'),
                ),
              ],
            ],
          ),
          const Spacer(),
          // Routinery-style controls: pause | done (primary) | skip.
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: _rowButton,
                  onPressed: paused ? notifier.resume : notifier.pause,
                  child: _PauseLabel(paused: paused),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: _rowButton,
                  onPressed: notifier.markDone,
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_rounded, size: 20),
                        SizedBox(width: 6),
                        Text('Done'),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  style: _rowButton,
                  onPressed: skip,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // It records the step as skipped; Done is the finish.
                    child: Text(
                      session.isLastStep ? 'Skip & finish' : 'Skip step',
                    ),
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

/// Skips the current step and offers Undo; the body button and the header
/// menu both use it so the two skips behave the same.
void skipWithUndo(BuildContext context, WidgetRef ref) {
  final notifier = ref.read(sessionControllerProvider.notifier);
  notifier.skip();
  if (!notifier.canUndoSkip) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Step skipped'),
        duration: const Duration(seconds: 4),
        // Snackbars with an action stay up by default; Undo is short-lived.
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: notifier.undoSkip),
      ),
    );
}

final _rowButton = ButtonStyle(
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
);

/// "− 5m +" pill: shortens or lengthens the current step by a minute.
class _TimeAdjustChip extends StatelessWidget {
  const _TimeAdjustChip({
    required this.label,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'One minute less',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded, size: 18),
            onPressed: onMinus,
          ),
          Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
          IconButton(
            tooltip: 'One minute more',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: onPlus,
          ),
        ],
      ),
    );
  }
}

/// Reorders the rest of this run; pops the new id order, or null.
class _RearrangeSheet extends StatefulWidget {
  const _RearrangeSheet({required this.steps});

  final List<RunnerStep> steps;

  @override
  State<_RearrangeSheet> createState() => _RearrangeSheetState();
}

class _RearrangeSheetState extends State<_RearrangeSheet> {
  late final _steps = [...widget.steps];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Rearrange next steps',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context)
                            .pop([for (final s in _steps) s.stepId]),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                itemCount: _steps.length,
                onReorderStart: (_) => HapticFeedback.selectionClick(),
                onReorderItem: (oldIndex, newIndex) => setState(() {
                  _steps.insert(newIndex, _steps.removeAt(oldIndex));
                }),
                // The handle drags at once; long-press anywhere still works.
                itemBuilder: (context, index) => ListTile(
                  key: ValueKey(_steps[index].stepId),
                  leading: ReorderableDragStartListener(
                    index: index,
                    child: const Icon(Icons.drag_handle),
                  ),
                  title: Text(_steps[index].title),
                  subtitle: Text(_shortDuration(_steps[index].durationSecs)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "20m", "45s" or "5m 5s", like Routinery's duration chips.
String _shortDuration(int secs) {
  if (secs < 60) return '${secs}s';
  final m = secs ~/ 60;
  final s = secs % 60;
  return s == 0 ? '${m}m' : '${m}m ${s}s';
}

class _PauseLabel extends StatelessWidget {
  const _PauseLabel({required this.paused});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    // Three buttons share the row now; shrink the label rather than clip it.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            size: 20,
          ),
          const SizedBox(width: 4),
          Text(paused ? 'Resume' : 'Pause'),
        ],
      ),
    );
  }
}

const _moods = ['😣', '😕', '😐', '🙂', '😄'];
const _moodLabels = ['Rough', 'Meh', 'Okay', 'Good', 'Great'];

/// Shown when a run finishes: what got done, a mood pick, run again.
class _CompletedView extends ConsumerStatefulWidget {
  const _CompletedView({required this.session, required this.onExit});

  final RunnerSession session;
  final VoidCallback onExit;

  @override
  ConsumerState<_CompletedView> createState() => _CompletedViewState();
}

class _CompletedViewState extends ConsumerState<_CompletedView> {
  int? _mood;

  @override
  void initState() {
    super.initState();
    // A skip's Undo means nothing once the run is over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = widget.session;
    final notifier = ref.read(sessionControllerProvider.notifier);
    final done = session.results
        .where((r) => r.status == StepStatus.done)
        .length;
    final skipped = session.results.length - done;
    final elapsed = (session.stepEndsAtMs - session.startedAtMs) ~/ 1000;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      children: [
        Center(
          child: ProgressRing(
            value: 1,
            size: 190,
            strokeWidth: 12,
            dotted: true,
            child: Icon(Icons.check_rounded, size: 64, color: scheme.primary),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Routine complete',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          '${session.steps.length} steps · ${_formatDuration(elapsed.clamp(0, 359999))}'
          '${skipped > 0 ? ' · $skipped skipped' : ''}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text('How did it feel?', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < _moods.length; i++)
                      Semantics(
                        button: true,
                        selected: _mood == i + 1,
                        label: _moodLabels[i],
                        child: InkResponse(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _mood = i + 1);
                            notifier.setMood(i + 1);
                          },
                          radius: 28,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _mood == i + 1
                                  ? scheme.primary.withValues(alpha: 0.16)
                                  : Colors.transparent,
                            ),
                            child: ExcludeSemantics(
                              child: Text(
                                _moods[i],
                                style: const TextStyle(fontSize: 30),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (_mood != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Saved: ${_moodLabels[_mood! - 1]}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: () => notifier.start(session.routineId, session.steps),
          child: const Text('Run again'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: widget.onExit, child: const Text('Done')),
      ],
    );
  }
}

/// Three slow breaths before the first step; skippable.
class _BreathingIntro extends StatefulWidget {
  const _BreathingIntro({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_BreathingIntro> createState() => _BreathingIntroState();
}

class _BreathingIntroState extends State<_BreathingIntro>
    with SingleTickerProviderStateMixin {
  static const _cycles = 3;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8 * _cycles),
  )..forward().whenComplete(_finish);
  var _finished = false;

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value * _cycles;
        final inCycle = t - t.floor();
        final inhale = inCycle < 0.5;
        // Ring fills while breathing in and empties while breathing out.
        final fill = inhale ? inCycle * 2 : 2 - inCycle * 2;
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Center(
                child: ProgressRing(
                  value: fill,
                  size: 260,
                  strokeWidth: 14,
                  dotted: true,
                  child: Text(
                    inhale ? 'Breathe in' : 'Breathe out',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Breath ${(t.floor() + 1).clamp(1, _cycles)} of $_cycles',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _finish,
                  child: const Text('Skip warm-up'),
                ),
              ),
            ],
          ),
        );
      },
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
