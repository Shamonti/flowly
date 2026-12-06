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
    this.autoNext = false,
  });

  final String stepId;
  final String title;
  final int durationSecs;
  final bool isBreak;
  final String notes;

  /// Relative `media/...` path, resolved through `MediaStore`.
  final String? imagePath;

  /// True: moves on by itself when time runs out. False: counts up in
  /// overtime until the user taps Done.
  final bool autoNext;

  RunnerStep withDuration(int secs) => RunnerStep(
    stepId: stepId,
    title: title,
    durationSecs: secs,
    isBreak: isBreak,
    notes: notes,
    imagePath: imagePath,
    autoNext: autoNext,
  );

  Map<String, Object?> toJson() => {
    'stepId': stepId,
    'title': title,
    'durationSecs': durationSecs,
    'isBreak': isBreak,
    'notes': notes,
    'imagePath': imagePath,
    'autoNext': autoNext,
  };

  factory RunnerStep.fromJson(Map<String, Object?> json) => RunnerStep(
    stepId: json['stepId']! as String,
    title: json['title']! as String,
    durationSecs: json['durationSecs']! as int,
    isBreak: json['isBreak'] as bool? ?? false,
    notes: json['notes'] as String? ?? '',
    imagePath: json['imagePath'] as String?,
    autoNext: json['autoNext'] as bool? ?? false,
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
    this.results = const [],
  });

  final String routineId;
  final List<RunnerStep> steps;
  final int currentIndex;
  final RunnerPhase phase;
  final int stepEndsAtMs;

  /// Signed seconds left in the current step, frozen at pause: negative
  /// means the step was paused in overtime, so resuming keeps counting up.
  /// Authoritative only when [phase] is paused or completed; while running,
  /// use [secsLeftAt].
  final int remainingSecs;
  final int startedAtMs;
  final List<StepResult> results;

  RunnerStep get currentStep => steps[currentIndex];
  bool get isLastStep => currentIndex == steps.length - 1;

  /// Signed seconds left as of [now] (negative = overtime). Always derived
  /// from the absolute [stepEndsAtMs] while running, so missed ticks don't
  /// matter.
  int secsLeftAt(DateTime now) {
    if (phase != RunnerPhase.running) return remainingSecs;
    final msLeft = stepEndsAtMs - now.millisecondsSinceEpoch;
    return msLeft > 0 ? (msLeft / 1000).ceil() : -(-msLeft ~/ 1000);
  }

  /// Seconds left in the current step as of [now], never below zero.
  int remainingSecsAt(DateTime now) {
    final left = secsLeftAt(now);
    return left > 0 ? left : 0;
  }

  /// Seconds past the step's end while it waits for Done (steps without
  /// Auto-next only). Keeps its value while paused.
  int overtimeSecsAt(DateTime now) {
    if (currentStep.autoNext || phase == RunnerPhase.completed) return 0;
    final left = secsLeftAt(now);
    return left < 0 ? -left : 0;
  }

  /// The current step's time ran out and it is waiting for Done.
  bool isTimeUpAt(DateTime now) =>
      phase != RunnerPhase.completed &&
      !currentStep.autoNext &&
      remainingSecsAt(now) == 0;

  /// Seconds spent on the current step so far, overtime included.
  int stepElapsedSecsAt(DateTime now) {
    final duration = currentStep.durationSecs;
    if (phase != RunnerPhase.running) {
      final spent = duration - remainingSecs;
      return spent > 0 ? spent : 0;
    }
    final ms = duration * 1000 - (stepEndsAtMs - now.millisecondsSinceEpoch);
    return ms > 0 ? (ms / 1000).round() : 0;
  }

  RunnerSession copyWith({
    List<RunnerStep>? steps,
    int? currentIndex,
    RunnerPhase? phase,
    int? stepEndsAtMs,
    int? remainingSecs,
    int? startedAtMs,
    List<StepResult>? results,
  }) => RunnerSession(
    routineId: routineId,
    steps: steps ?? this.steps,
    currentIndex: currentIndex ?? this.currentIndex,
    phase: phase ?? this.phase,
    stepEndsAtMs: stepEndsAtMs ?? this.stepEndsAtMs,
    remainingSecs: remainingSecs ?? this.remainingSecs,
    startedAtMs: startedAtMs ?? this.startedAtMs,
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
    // An old session-level 'autoNext' key is ignored; it is per step now.
    results: ((json['results'] as List?) ?? const [])
        .map((e) => StepResult.fromJson((e as Map).cast<String, Object?>()))
        .toList(),
  );
}
