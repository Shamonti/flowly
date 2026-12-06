import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clock.dart';
import '../../data/models/history_entry.dart';
import '../../data/repositories/history_repository.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/session_repository.dart';
import 'runner_models.dart';

final sessionControllerProvider =
    NotifierProvider<SessionController, RunnerSession?>(SessionController.new);

/// Owns the one active runner session: start/pause/resume/skip/mark-done/
/// reset, plus wall-clock auto-advance and kill/restore reconciliation.
///
/// Time is always derived from [stepEndsAtMs] vs. the current clock, never
/// from counting ticks, so a missed tick (backgrounded app, killed process)
/// can never desync the remaining time.
class SessionController extends Notifier<RunnerSession?> {
  /// Session as it was right before the last non-final skip; memory only.
  RunnerSession? _beforeSkip;

  /// History entry written by the most recent completion, for the mood pick.
  String? lastHistoryId;

  @override
  RunnerSession? build() {
    final loaded = _repo.load();
    if (loaded == null) return null;
    final reconciled = _reconcile(loaded, _clock.now());
    if (reconciled.phase == RunnerPhase.completed) {
      unawaited(_recordCompletion(reconciled, _endedAt(reconciled)));
    } else if (!identical(reconciled, loaded)) {
      unawaited(_repo.save(reconciled));
    }
    return reconciled;
  }

  Clock get _clock => ref.read(clockProvider);
  SessionRepository get _repo => ref.read(sessionRepositoryProvider);
  HistoryRepository get _history => ref.read(historyRepositoryProvider);

  bool get canUndoSkip => _beforeSkip != null;

  void start(String routineId, List<RunnerStep> steps, {bool autoNext = true}) {
    if (steps.isEmpty) return;
    final nowMs = _clock.now().millisecondsSinceEpoch;
    _set(
      RunnerSession(
        routineId: routineId,
        steps: steps,
        currentIndex: 0,
        phase: RunnerPhase.running,
        stepEndsAtMs: nowMs + steps.first.durationSecs * 1000,
        remainingSecs: steps.first.durationSecs,
        startedAtMs: nowMs,
        autoNext: autoNext,
      ),
    );
  }

  void pause() {
    final session = state;
    if (session == null || session.phase != RunnerPhase.running) return;
    _set(
      session.copyWith(
        phase: RunnerPhase.paused,
        remainingSecs: session.remainingSecsAt(_clock.now()),
      ),
    );
  }

  void resume() {
    final session = state;
    if (session == null || session.phase != RunnerPhase.paused) return;
    final nowMs = _clock.now().millisecondsSinceEpoch;
    _set(
      session.copyWith(
        phase: RunnerPhase.running,
        stepEndsAtMs: nowMs + session.remainingSecs * 1000,
      ),
    );
  }

  /// Leave the current step unfinished and move on (or finish).
  void skip() {
    final session = state;
    if (session == null || session.phase == RunnerPhase.completed) return;
    final undo = session.isLastStep
        ? null
        : session.copyWith(
            remainingSecs: session.remainingSecsAt(_clock.now()),
          );
    _advance(StepStatus.skipped);
    _beforeSkip = undo;
  }

  /// The current step is done; move on (or finish).
  void markDone() => _advance(StepStatus.done);

  /// Restores the step that was just skipped, with the time it had left.
  void undoSkip() {
    final previous = _beforeSkip;
    final session = state;
    if (previous == null ||
        session == null ||
        session.phase == RunnerPhase.completed) {
      return;
    }
    final restored = previous.phase == RunnerPhase.running
        ? previous.copyWith(
            stepEndsAtMs:
                _clock.now().millisecondsSinceEpoch +
                previous.remainingSecs * 1000,
          )
        : previous;
    _set(restored);
  }

  void reset() {
    _beforeSkip = null;
    state = null;
    unawaited(_repo.clear());
  }

  /// Records a 1..5 mood on the run that just completed.
  Future<void> setMood(int mood) async {
    final id = lastHistoryId;
    if (id == null || mood < 1 || mood > 5) return;
    final entries = await _history.list();
    for (final entry in entries) {
      if (entry.id != id) continue;
      final detail = entry.detailJson == null
          ? <String, Object?>{}
          : (jsonDecode(entry.detailJson!) as Map).cast<String, Object?>();
      detail['mood'] = mood;
      await _history.save(entry.copyWith(detailJson: jsonEncode(detail)));
      return;
    }
  }

  /// Call about once a second while running; only actually changes state
  /// when the current step's wall-clock end time has passed. Uses the same
  /// reconciliation as kill/restore so a missed tick (background throttle,
  /// device sleep) that spans multiple overdue steps still lands on the
  /// correct step instead of only advancing by one.
  void tick() {
    final session = state;
    if (session == null || session.phase != RunnerPhase.running) return;
    final reconciled = _reconcile(session, _clock.now());
    if (identical(reconciled, session)) return;
    _beforeSkip = null;
    state = reconciled;
    if (reconciled.phase == RunnerPhase.completed) {
      unawaited(_recordCompletion(reconciled, _endedAt(reconciled)));
    } else {
      unawaited(_repo.save(reconciled));
    }
  }

  /// Every user-visible change except skip clears the undo snapshot.
  void _set(RunnerSession next) {
    _beforeSkip = null;
    state = next;
    unawaited(_repo.save(next));
  }

  void _advance(StepStatus status) {
    final session = state;
    if (session == null || session.phase == RunnerPhase.completed) return;
    final now = _clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    final results = [
      ...session.results,
      StepResult(
        stepId: session.currentStep.stepId,
        title: session.currentStep.title,
        status: status,
        secs: session.stepElapsedSecsAt(now),
      ),
    ];
    if (session.isLastStep) {
      final completed = session.copyWith(
        phase: RunnerPhase.completed,
        remainingSecs: 0,
        stepEndsAtMs: nowMs,
        results: results,
      );
      _beforeSkip = null;
      state = completed;
      unawaited(_recordCompletion(completed, now));
      return;
    }
    final nextIndex = session.currentIndex + 1;
    final nextStep = session.steps[nextIndex];
    _set(
      session.copyWith(
        currentIndex: nextIndex,
        phase: RunnerPhase.running,
        stepEndsAtMs: nowMs + nextStep.durationSecs * 1000,
        remainingSecs: nextStep.durationSecs,
        results: results,
      ),
    );
  }

  Future<void> _recordCompletion(
    RunnerSession session,
    DateTime endedAt,
  ) async {
    final startedAt = DateTime.fromMillisecondsSinceEpoch(session.startedAtMs);
    final id = 'history-${endedAt.microsecondsSinceEpoch}';
    lastHistoryId = id;
    await _history.save(
      HistoryEntry(
        id: id,
        routineId: session.routineId,
        startedAt: startedAt,
        endedAt: endedAt,
        stepsCompleted: session.steps.length,
        totalTimeSecs: endedAt.difference(startedAt).inSeconds,
        detailJson: jsonEncode({
          'steps': session.results.map((r) => r.toJson()).toList(),
        }),
      ),
    );
    await _repo.clear();
  }

  DateTime _endedAt(RunnerSession session) =>
      DateTime.fromMillisecondsSinceEpoch(session.stepEndsAtMs);

  /// Fast-forwards a running session past any steps whose wall-clock end
  /// already passed while the app wasn't ticking (killed/backgrounded).
  /// Paused/completed sessions need no reconciliation: their remaining
  /// time was frozen, not wall-clock anchored. With auto-advance off a
  /// finished step just waits (overtime) for the user to tick it done.
  RunnerSession _reconcile(RunnerSession session, DateTime now) {
    if (session.phase != RunnerPhase.running || !session.autoNext) {
      return session;
    }
    final nowMs = now.millisecondsSinceEpoch;
    var index = session.currentIndex;
    var endsAt = session.stepEndsAtMs;
    final results = [...session.results];
    while (nowMs >= endsAt) {
      final step = session.steps[index];
      results.add(
        StepResult(
          stepId: step.stepId,
          title: step.title,
          status: StepStatus.done,
          secs: step.durationSecs,
        ),
      );
      if (index == session.steps.length - 1) {
        return session.copyWith(
          phase: RunnerPhase.completed,
          currentIndex: index,
          stepEndsAtMs: endsAt,
          remainingSecs: 0,
          results: results,
        );
      }
      index++;
      endsAt += session.steps[index].durationSecs * 1000;
    }
    if (index == session.currentIndex && endsAt == session.stepEndsAtMs) {
      return session;
    }
    return session.copyWith(
      currentIndex: index,
      stepEndsAtMs: endsAt,
      results: results,
    );
  }
}
