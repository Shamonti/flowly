import 'dart:async' show unawaited;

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

  void start(String routineId, List<RunnerStep> steps) {
    if (steps.isEmpty) return;
    final nowMs = _clock.now().millisecondsSinceEpoch;
    final session = RunnerSession(
      routineId: routineId,
      steps: steps,
      currentIndex: 0,
      phase: RunnerPhase.running,
      stepEndsAtMs: nowMs + steps.first.durationSecs * 1000,
      remainingSecs: steps.first.durationSecs,
      startedAtMs: nowMs,
    );
    state = session;
    unawaited(_repo.save(session));
  }

  void pause() {
    final session = state;
    if (session == null || session.phase != RunnerPhase.running) return;
    final paused = session.copyWith(
      phase: RunnerPhase.paused,
      remainingSecs: session.remainingSecsAt(_clock.now()),
    );
    state = paused;
    unawaited(_repo.save(paused));
  }

  void resume() {
    final session = state;
    if (session == null || session.phase != RunnerPhase.paused) return;
    final nowMs = _clock.now().millisecondsSinceEpoch;
    final resumed = session.copyWith(
      phase: RunnerPhase.running,
      stepEndsAtMs: nowMs + session.remainingSecs * 1000,
    );
    state = resumed;
    unawaited(_repo.save(resumed));
  }

  /// Advance to the next step (or finish) without waiting for the timer.
  void skip() => _advance();

  /// Same effect as [skip]: the current step is done, move on.
  void markDone() => _advance();

  void reset() {
    state = null;
    unawaited(_repo.clear());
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
    state = reconciled;
    if (reconciled.phase == RunnerPhase.completed) {
      unawaited(_recordCompletion(reconciled, _endedAt(reconciled)));
    } else {
      unawaited(_repo.save(reconciled));
    }
  }

  void _advance() {
    final session = state;
    if (session == null) return;
    final nowMs = _clock.now().millisecondsSinceEpoch;
    if (session.isLastStep) {
      final completed = session.copyWith(
        phase: RunnerPhase.completed,
        remainingSecs: 0,
        stepEndsAtMs: nowMs,
      );
      state = completed;
      unawaited(_recordCompletion(completed, _clock.now()));
      return;
    }
    final nextIndex = session.currentIndex + 1;
    final nextStep = session.steps[nextIndex];
    final advanced = session.copyWith(
      currentIndex: nextIndex,
      phase: RunnerPhase.running,
      stepEndsAtMs: nowMs + nextStep.durationSecs * 1000,
      remainingSecs: nextStep.durationSecs,
    );
    state = advanced;
    unawaited(_repo.save(advanced));
  }

  Future<void> _recordCompletion(
    RunnerSession session,
    DateTime endedAt,
  ) async {
    final startedAt = DateTime.fromMillisecondsSinceEpoch(session.startedAtMs);
    await _history.save(
      HistoryEntry(
        id: 'history-${endedAt.microsecondsSinceEpoch}',
        routineId: session.routineId,
        startedAt: startedAt,
        endedAt: endedAt,
        stepsCompleted: session.steps.length,
        totalTimeSecs: endedAt.difference(startedAt).inSeconds,
      ),
    );
    await _repo.clear();
  }

  DateTime _endedAt(RunnerSession session) =>
      DateTime.fromMillisecondsSinceEpoch(session.stepEndsAtMs);

  /// Fast-forwards a running session past any steps whose wall-clock end
  /// already passed while the app wasn't ticking (killed/backgrounded).
  /// Paused/completed sessions need no reconciliation: their remaining
  /// time was frozen, not wall-clock anchored.
  RunnerSession _reconcile(RunnerSession session, DateTime now) {
    if (session.phase != RunnerPhase.running) return session;
    final nowMs = now.millisecondsSinceEpoch;
    var index = session.currentIndex;
    var endsAt = session.stepEndsAtMs;
    while (nowMs >= endsAt) {
      if (index == session.steps.length - 1) {
        return session.copyWith(
          phase: RunnerPhase.completed,
          currentIndex: index,
          stepEndsAtMs: endsAt,
          remainingSecs: 0,
        );
      }
      index++;
      endsAt += session.steps[index].durationSecs * 1000;
    }
    if (index == session.currentIndex && endsAt == session.stepEndsAtMs) {
      return session;
    }
    return session.copyWith(currentIndex: index, stepEndsAtMs: endsAt);
  }
}
