import 'package:flowly/core/clock.dart';
import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/data/repositories/providers.dart';
import 'package:flowly/data/repositories/session_repository.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/features/runner/session_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeClock implements Clock {
  FakeClock(this.current);
  DateTime current;

  @override
  DateTime now() => current;
}

class FakeSessionRepository implements SessionRepository {
  RunnerSession? stored;
  int saves = 0;
  int clears = 0;

  @override
  RunnerSession? load() => stored;

  @override
  Future<void> save(RunnerSession session) async {
    stored = session;
    saves++;
  }

  @override
  Future<void> clear() async {
    stored = null;
    clears++;
  }
}

class FakeHistoryRepository implements HistoryRepository {
  final entries = <HistoryEntry>[];

  @override
  Future<void> delete(String id) async {
    entries.removeWhere((entry) => entry.id == id);
  }

  @override
  Future<List<HistoryEntry>> list() async => entries;

  @override
  Future<List<HistoryEntry>> listByRoutine(String routineId) async =>
      entries.where((entry) => entry.routineId == routineId).toList();

  @override
  Future<void> save(HistoryEntry entry) async {
    entries.add(entry);
  }
}

List<RunnerStep> _steps() => const [
  RunnerStep(stepId: 's1', title: 'Hydrate', durationSecs: 60, isBreak: false),
  RunnerStep(stepId: 's2', title: 'Stretch', durationSecs: 30, isBreak: false),
  RunnerStep(stepId: 's3', title: 'Plan', durationSecs: 45, isBreak: false),
];

ProviderContainer _container(
  FakeClock clock,
  FakeSessionRepository repo, [
  FakeHistoryRepository? history,
]) {
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock),
      sessionRepositoryProvider.overrideWithValue(repo),
      historyRepositoryProvider.overrideWithValue(
        history ?? FakeHistoryRepository(),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  final base = DateTime.utc(2026, 1, 1, 9);

  test('start begins at step 0 running with wall-clock stepEndsAt', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final container = _container(clock, repo);
    final notifier = container.read(sessionControllerProvider.notifier);

    notifier.start('routine-1', _steps());

    final session = container.read(sessionControllerProvider)!;
    expect(session.currentIndex, 0);
    expect(session.phase, RunnerPhase.running);
    expect(session.stepEndsAtMs, base.millisecondsSinceEpoch + 60000);
    expect(repo.stored, isNotNull);
  });

  test('wall-clock remaining is derived from stepEndsAt, not tick count', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final container = _container(clock, repo);
    container.read(sessionControllerProvider.notifier).start('r', _steps());
    final session = container.read(sessionControllerProvider)!;

    // Jump the clock forward without ever calling tick().
    final later = base.add(const Duration(seconds: 37));
    expect(session.remainingSecsAt(later), 23);
  });

  test('tick does nothing before stepEndsAt, auto-advances once it passes', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final container = _container(clock, repo);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());

    clock.current = base.add(const Duration(seconds: 10));
    notifier.tick();
    expect(container.read(sessionControllerProvider)!.currentIndex, 0);

    clock.current = base.add(const Duration(seconds: 60));
    notifier.tick();
    final session = container.read(sessionControllerProvider)!;
    expect(session.currentIndex, 1);
    expect(session.currentStep.title, 'Stretch');
    expect(session.stepEndsAtMs, clock.current.millisecondsSinceEpoch + 30000);
  });

  test('skip advances immediately and completes after the last step', () async {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final history = FakeHistoryRepository();
    final container = _container(clock, repo, history);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());

    notifier.skip();
    expect(
      container.read(sessionControllerProvider)!.currentStep.title,
      'Stretch',
    );

    notifier.skip();
    expect(
      container.read(sessionControllerProvider)!.currentStep.title,
      'Plan',
    );

    notifier.skip();
    final done = container.read(sessionControllerProvider)!;
    await Future<void>.delayed(Duration.zero);
    expect(done.phase, RunnerPhase.completed);
    expect(
      repo.stored,
      isNull,
      reason: 'completed sessions are not restorable',
    );
    expect(history.entries.single.routineId, 'r');
    expect(history.entries.single.stepsCompleted, 3);
  });

  test('pause freezes remaining time; resume re-anchors stepEndsAt to now', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final container = _container(clock, repo);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());

    clock.current = base.add(const Duration(seconds: 40));
    notifier.pause();
    var session = container.read(sessionControllerProvider)!;
    expect(session.phase, RunnerPhase.paused);
    expect(session.remainingSecs, 20);

    // Time passing while paused must not change the frozen remainder.
    clock.current = base.add(const Duration(seconds: 500));
    expect(
      container.read(sessionControllerProvider)!.remainingSecsAt(clock.current),
      20,
    );

    notifier.resume();
    session = container.read(sessionControllerProvider)!;
    expect(session.phase, RunnerPhase.running);
    expect(session.stepEndsAtMs, clock.current.millisecondsSinceEpoch + 20000);
  });

  test('reset clears both state and persisted session', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final container = _container(clock, repo);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());

    notifier.reset();

    expect(container.read(sessionControllerProvider), isNull);
    expect(repo.stored, isNull);
    expect(repo.clears, 1);
  });

  test(
    'restore fast-forwards through steps that fully elapsed while killed',
    () {
      final repo = FakeSessionRepository();
      repo.stored = RunnerSession(
        routineId: 'r',
        steps: _steps(),
        currentIndex: 0,
        phase: RunnerPhase.running,
        stepEndsAtMs: base.millisecondsSinceEpoch + 60000,
        remainingSecs: 60,
        startedAtMs: base.millisecondsSinceEpoch,
      );
      // App was killed; it comes back 100s into step 0 (60s) + step 1 (30s) = 90s,
      // so it should land 10s into step 2 ("Plan").
      final restartClock = FakeClock(base.add(const Duration(seconds: 100)));
      final container = _container(restartClock, repo);

      final session = container.read(sessionControllerProvider)!;
      expect(session.currentIndex, 2);
      expect(session.currentStep.title, 'Plan');
      expect(session.remainingSecsAt(restartClock.current), 35);
    },
  );

  test(
    'restore marks the session completed if the whole routine elapsed',
    () async {
      final repo = FakeSessionRepository();
      repo.stored = RunnerSession(
        routineId: 'r',
        steps: _steps(),
        currentIndex: 0,
        phase: RunnerPhase.running,
        stepEndsAtMs: base.millisecondsSinceEpoch + 60000,
        remainingSecs: 60,
        startedAtMs: base.millisecondsSinceEpoch,
      );
      final restartClock = FakeClock(base.add(const Duration(hours: 1)));
      final container = _container(restartClock, repo);

      final session = container.read(sessionControllerProvider)!;
      await Future<void>.delayed(Duration.zero);
      expect(session.phase, RunnerPhase.completed);
      expect(
        repo.stored,
        isNull,
        reason: 'completed sessions are cleared on restore',
      );
    },
  );

  test(
    'paused sessions restore with their frozen remaining time untouched',
    () {
      final repo = FakeSessionRepository();
      repo.stored = RunnerSession(
        routineId: 'r',
        steps: _steps(),
        currentIndex: 1,
        phase: RunnerPhase.paused,
        stepEndsAtMs: 0,
        remainingSecs: 12,
        startedAtMs: base.millisecondsSinceEpoch,
      );
      final restartClock = FakeClock(base.add(const Duration(days: 1)));
      final container = _container(restartClock, repo);

      final session = container.read(sessionControllerProvider)!;
      expect(session.phase, RunnerPhase.paused);
      expect(session.currentIndex, 1);
      expect(session.remainingSecsAt(restartClock.current), 12);
    },
  );

  test('auto-advance off waits at zero; Done records a done result', () {
    final clock = FakeClock(base);
    final container = _container(clock, FakeSessionRepository());
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps(), autoNext: false);

    clock.current = base.add(const Duration(seconds: 75));
    notifier.tick();
    var session = container.read(sessionControllerProvider)!;
    expect(session.currentIndex, 0);
    expect(session.remainingSecsAt(clock.current), 0);
    expect(session.overtimeSecsAt(clock.current), 15);

    notifier.markDone();
    session = container.read(sessionControllerProvider)!;
    expect(session.currentIndex, 1);
    expect(session.results.single.status, StepStatus.done);
    expect(session.results.single.secs, 75);
  });

  test('skip records a skipped result and undo restores the step', () {
    final clock = FakeClock(base);
    final container = _container(clock, FakeSessionRepository());
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());

    clock.current = base.add(const Duration(seconds: 20));
    notifier.skip();
    var session = container.read(sessionControllerProvider)!;
    expect(session.results.single.status, StepStatus.skipped);
    expect(notifier.canUndoSkip, isTrue);

    clock.current = base.add(const Duration(seconds: 25));
    notifier.undoSkip();
    session = container.read(sessionControllerProvider)!;
    expect(session.currentIndex, 0);
    expect(session.results, isEmpty);
    // 40s were left at skip time; undo re-anchors them to now.
    expect(session.remainingSecsAt(clock.current), 40);
    expect(notifier.canUndoSkip, isFalse);
  });

  test('restored session keeps results; old JSON without them loads', () {
    final clock = FakeClock(base);
    final repo = FakeSessionRepository();
    final first = _container(clock, repo);
    final notifier = first.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps());
    notifier.skip();

    final restored = _container(clock, repo).read(sessionControllerProvider)!;
    expect(restored.results.single.stepId, 's1');

    final legacy = repo.stored!.toJson()
      ..remove('results')
      ..remove('autoNext');
    final old = RunnerSession.fromJson(legacy);
    expect(old.results, isEmpty);
    expect(old.autoNext, isTrue);
  });

  test('setMood stores mood on the finished run history entry', () async {
    final clock = FakeClock(base);
    final history = FakeHistoryRepository();
    final container = _container(clock, FakeSessionRepository(), history);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start('r', _steps().take(1).toList());
    notifier.skip();
    await Future<void>.delayed(Duration.zero);

    await notifier.setMood(3);
    expect(history.entries.last.detailJson, contains('"mood":3'));
    expect(history.entries.last.detailJson, contains('"status":"skipped"'));
  });
}
