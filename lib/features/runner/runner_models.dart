/// Runtime phase of a runner session.
enum RunnerPhase { running, paused, completed }

/// Step snapshot captured into the session when it starts, so a running
/// session is unaffected by later edits to the routine's steps.
class RunnerStep {
  const RunnerStep({
    required this.stepId,
    required this.title,
    required this.durationSecs,
    required this.isBreak,
    this.notes = '',
    this.imagePath,
  });

  final String stepId;
  final String title;
  final int durationSecs;
  final bool isBreak;
  final String notes;

  /// Relative `media/...` path, resolved through `MediaStore`.
  final String? imagePath;

  Map<String, Object?> toJson() => {
    'stepId': stepId,
    'title': title,
    'durationSecs': durationSecs,
    'isBreak': isBreak,
    'notes': notes,
    'imagePath': imagePath,
  };

  factory RunnerStep.fromJson(Map<String, Object?> json) => RunnerStep(
    stepId: json['stepId']! as String,
    title: json['title']! as String,
    durationSecs: json['durationSecs']! as int,
    isBreak: json['isBreak'] as bool? ?? false,
    notes: json['notes'] as String? ?? '',
    imagePath: json['imagePath'] as String?,
  );
}

enum StepStatus { done, skipped }

/// How one step of a run ended, kept for task reports.
class StepResult {
  const StepResult({
    required this.stepId,
    required this.title,
    required this.status,
    required this.secs,
  });

  final String stepId;
  final String title;
  final StepStatus status;

  /// Seconds actually spent on the step (includes overtime).
  final int secs;

  Map<String, Object?> toJson() => {
    'stepId': stepId,
    'title': title,
    'status': status.name,
    'secs': secs,
  };

  factory StepResult.fromJson(Map<String, Object?> json) => StepResult(
    stepId: json['stepId']! as String,
    title: json['title'] as String? ?? '',
    status: StepStatus.values.byName(json['status']! as String),
    secs: json['secs']! as int,
  );
}

/// A wall-clock-anchored running routine. [stepEndsAtMs] is the epoch-ms
/// moment the current step ends; it is the only source of truth for "how
/// much time is left" while running. Never derive remaining time from a
/// decrementing tick counter, that drifts and breaks across kill/restore.
class RunnerSession {
  const RunnerSession({
    required this.routineId,
    required this.steps,
    required this.currentIndex,
    required this.phase,
    required this.stepEndsAtMs,
    required this.remainingSecs,
    required this.startedAtMs,
    this.autoNext = true,
    this.results = const [],
  });

  final String routineId;
  final List<RunnerStep> steps;
  final int currentIndex;
  final RunnerPhase phase;
  final int stepEndsAtMs;

  /// Remaining seconds in the current step. Authoritative only when
  /// [phase] is paused or completed; while running, use [remainingSecsAt].
  final int remainingSecs;
  final int startedAtMs;

  /// False: a finished step waits for the user to tick it done.
  final bool autoNext;
  final List<StepResult> results;

  RunnerStep get currentStep => steps[currentIndex];
  bool get isLastStep => currentIndex == steps.length - 1;

  /// Seconds left in the current step as of [now]. Always derived from the
  /// absolute [stepEndsAtMs], so it is correct even if ticks were missed.
  int remainingSecsAt(DateTime now) {
    if (phase != RunnerPhase.running) return remainingSecs;
    final msLeft = stepEndsAtMs - now.millisecondsSinceEpoch;
    return msLeft > 0 ? (msLeft / 1000).ceil() : 0;
  }

  /// Seconds past the step's end while waiting for a manual tick
  /// (only when [autoNext] is false).
  int overtimeSecsAt(DateTime now) {
    if (autoNext || phase != RunnerPhase.running) return 0;
    final msOver = now.millisecondsSinceEpoch - stepEndsAtMs;
    return msOver > 0 ? msOver ~/ 1000 : 0;
  }

  /// Seconds spent on the current step so far, overtime included.
  int stepElapsedSecsAt(DateTime now) {
    final duration = currentStep.durationSecs;
    if (phase != RunnerPhase.running) {
      return (duration - remainingSecs).clamp(0, duration);
    }
    final ms = duration * 1000 - (stepEndsAtMs - now.millisecondsSinceEpoch);
    return ms > 0 ? (ms / 1000).round() : 0;
  }

  RunnerSession copyWith({
    int? currentIndex,
    RunnerPhase? phase,
    int? stepEndsAtMs,
    int? remainingSecs,
    int? startedAtMs,
    List<StepResult>? results,
  }) => RunnerSession(
    routineId: routineId,
    steps: steps,
    currentIndex: currentIndex ?? this.currentIndex,
    phase: phase ?? this.phase,
    stepEndsAtMs: stepEndsAtMs ?? this.stepEndsAtMs,
    remainingSecs: remainingSecs ?? this.remainingSecs,
    startedAtMs: startedAtMs ?? this.startedAtMs,
    autoNext: autoNext,
    results: results ?? this.results,
  );

  Map<String, Object?> toJson() => {
    'routineId': routineId,
    'steps': steps.map((s) => s.toJson()).toList(),
    'currentIndex': currentIndex,
    'phase': phase.name,
    'stepEndsAtMs': stepEndsAtMs,
    'remainingSecs': remainingSecs,
    'startedAtMs': startedAtMs,
    'autoNext': autoNext,
    'results': results.map((r) => r.toJson()).toList(),
  };

  factory RunnerSession.fromJson(Map<String, Object?> json) => RunnerSession(
    routineId: json['routineId']! as String,
    steps: (json['steps']! as List)
        .map((e) => RunnerStep.fromJson((e as Map).cast<String, Object?>()))
        .toList(),
    currentIndex: json['currentIndex']! as int,
    phase: RunnerPhase.values.byName(json['phase']! as String),
    stepEndsAtMs: json['stepEndsAtMs']! as int,
    remainingSecs: json['remainingSecs']! as int,
    startedAtMs:
        json['startedAtMs'] as int? ?? DateTime.now().millisecondsSinceEpoch,
    autoNext: json['autoNext'] as bool? ?? true,
    results: ((json['results'] as List?) ?? const [])
        .map((e) => StepResult.fromJson((e as Map).cast<String, Object?>()))
        .toList(),
  );
}
