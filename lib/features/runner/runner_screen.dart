import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/soft_widgets.dart';
import '../../data/models/routine_step.dart';
import '../../data/repositories/providers.dart';
import '../../services/media_store.dart';
import '../../services/noise_player.dart';
import '../../services/voice_guide.dart';
import '../settings/settings_controller.dart';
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
    this.autoNext = true,
    this.onlyStepIds,
  });

  final String routineId;
  final String routineName;
  final bool autoStart;

  /// Short-version run: only these steps, picked for this run. Null runs all.
  final Set<String>? onlyStepIds;

  /// The routine's auto-advance setting, snapshotted into the session.
  final bool autoNext;

  @override
  ConsumerState<RunnerScreen> createState() => _RunnerScreenState();
}

class _RunnerScreenState extends ConsumerState<RunnerScreen> {
  Timer? _ticker;
  var _missingSteps = false;
  final _noise = NoisePlayer();
  VoiceGuide? _voice;

  /// Set while the breathing warm-up plays; the run starts after it.
  List<RoutineStep>? _introSteps;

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
    unawaited(_noise.stop());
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
                ),
              )
              .toList(),
          autoNext: widget.autoNext,
        );
  }

  /// Voice on each new step; background noise follows running/paused.
  void _onSessionAudio(RunnerSession? previous, RunnerSession? next) {
    if (next == null || next.phase == RunnerPhase.completed) {
      unawaited(_noise.stop());
      return;
    }
    final newStep =
        previous == null ||
        previous.phase == RunnerPhase.completed ||
        previous.currentIndex != next.currentIndex;
    if (newStep && next.phase == RunnerPhase.running) {
      final voice = ref.read(voiceGuideProvider);
      _voice = voice;
      unawaited(voice.announce(next.currentStep));
    }
    if (!ref.read(backgroundNoiseProvider)) return;
    if (next.phase == RunnerPhase.running &&
        previous?.phase != RunnerPhase.running) {
      unawaited(_noise.start());
    } else if (next.phase == RunnerPhase.paused) {
      unawaited(_noise.pause());
    }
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
      _onSessionAudio(previous, next);
    });
    final session = ref.watch(sessionControllerProvider);

    return PopScope(
      canPop: false,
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
                    : ref.read(sessionControllerProvider.notifier).skip,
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
  });

  final String title;
  final String subtitle;
  final VoidCallback onClose;
  final VoidCallback? onSkip;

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
                  if (value == 'end') onClose();
                },
                itemBuilder: (context) => [
                  if (onSkip != null)
                    const PopupMenuItem(
                      value: 'skip',
                      child: Text('Skip this step'),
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
  const _RunnerBody({required this.session, required this.onExit});

  final RunnerSession session;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (session.phase == RunnerPhase.completed) {
      return _CompletedView(session: session, onExit: onExit);
    }
    final notifier = ref.read(sessionControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final step = session.currentStep;
    final remaining = session.remainingSecsAt(now);
    final overtime = session.overtimeSecsAt(now);
    final timeUp = !session.autoNext && remaining == 0;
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
    final ringSize = (MediaQuery.sizeOf(context).height * 0.36).clamp(
      180.0,
      300.0,
    );

    void skip() {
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
                        color: timeUp ? scheme.primary : null,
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
                        color: paused || timeUp
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontWeight: paused || timeUp ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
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
          Text(
            'Ends at ${TimeOfDay.fromDateTime(now.add(Duration(seconds: routineLeft))).format(context)}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          // Design's bottom action row: raised | gradient | raised.
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: _rowButton,
                  onPressed: skip,
                  child: Text(session.isLastStep ? 'Finish' : 'Skip step'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: session.autoNext
                    ? FilledButton(
                        style: _rowButton,
                        onPressed: paused ? notifier.resume : notifier.pause,
                        child: _PauseLabel(paused: paused),
                      )
                    : FilledButton(
                        style: _rowButton,
                        onPressed: notifier.markDone,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_rounded, size: 20),
                            SizedBox(width: 6),
                            Text('Done'),
                          ],
                        ),
                      ),
              ),
              if (!session.autoNext) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    style: _rowButton,
                    onPressed: paused ? notifier.resume : notifier.pause,
                    child: _PauseLabel(paused: paused),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

final _rowButton = ButtonStyle(
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
);

class _PauseLabel extends StatelessWidget {
  const _PauseLabel({required this.paused});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 20),
        const SizedBox(width: 4),
        Text(paused ? 'Resume' : 'Pause'),
      ],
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
          onPressed: () => notifier.start(
            session.routineId,
            session.steps,
            autoNext: session.autoNext,
          ),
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
