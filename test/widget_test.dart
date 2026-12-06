import 'dart:io';

import 'package:flowly/app.dart';
import 'package:flowly/core/widgets/soft_widgets.dart';
import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/models/routine.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/models/schedule.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/data/repositories/providers.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/schedule_repository.dart';
import 'package:flowly/data/repositories/session_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/features/routines/routine_list_screen.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/services/media_store.dart';
import 'package:flowly/services/schedule_reminder_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_settings_repository.dart';

void main() {
  testWidgets('routine list shows empty state and create CTA', (tester) async {
    await tester.pumpFlowly();

    expect(find.text('Build your first routine'), findsOneWidget);
    expect(find.text('Create routine'), findsOneWidget);
    expect(find.byTooltip('Create routine'), findsOneWidget);
  });

  testWidgets('routine list shows saved routines', (tester) async {
    final routines = _FakeRoutineRepository()
      ..seed(
        Routine(
          id: 'morning',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );

    await tester.pumpFlowly(routines: routines);

    expect(find.text('Your routines'), findsOneWidget);
    expect(find.text('Morning'), findsOneWidget);
  });

  testWidgets('delete routine asks for confirmation', (tester) async {
    final routines = _FakeRoutineRepository()
      ..seed(
        Routine(
          id: 'morning',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );

    await tester.pumpFlowly(routines: routines);
    await tester.ensureVisible(find.byTooltip('More for Morning'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More for Morning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete routine'));
    await tester.pumpAndSettle();

    expect(find.text('Delete routine?'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('card shows end time and short version opens a step picker', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(
        Routine(
          id: 'morning',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );
    RoutineStep step(String id, int order, {bool skip = false}) => RoutineStep(
      id: id,
      routineId: 'morning',
      order: order,
      title: id,
      durationSecs: 300,
      notes: '',
      skipInShort: skip,
    );
    final steps = _FakeStepRepository();
    await steps.save(step('Water', 0));
    await steps.save(step('Meditation', 1, skip: true));

    await tester.pumpFlowly(routines: routines, steps: steps);
    expect(find.textContaining('if started now'), findsOneWidget);

    Future<void> openMenu() async {
      // The card sits under the floating bottom bar until scrolled up.
      await tester.ensureVisible(find.byTooltip('More for Morning'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More for Morning'));
      await tester.pumpAndSettle();
    }

    await openMenu();
    await tester.tap(find.text('Start short version…'));
    await tester.pumpAndSettle();

    // Saved "skip on busy days" flags only set the starting selection.
    bool? checked(String title) => tester
        .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, title))
        .value;
    expect(checked('Water'), isTrue);
    expect(checked('Meditation'), isFalse);
    FilledButton start() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'));
    expect(start().onPressed, isNotNull);

    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();
    expect(checked('Water'), isFalse);
    expect(find.text('Pick at least one step'), findsOneWidget);
    expect(start().onPressed, isNull);

    // One step leaves nothing to drop: no short option.
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await steps.delete('Meditation');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    container.invalidate(routineStepsProvider('morning'));
    await tester.pumpAndSettle();
    await openMenu();
    expect(find.textContaining('Start short version'), findsNothing);
  });

  testWidgets('home has no search bar or sort button', (tester) async {
    final routines = _FakeRoutineRepository()
      ..seed(_routine('morning', 'Morning'));

    await tester.pumpFlowly(routines: routines);

    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Sort A–Z'), findsNothing);
    expect(find.byTooltip('Progress'), findsNothing);
    expect(find.byTooltip('Today'), findsOneWidget);
  });

  testWidgets('Today tab plans scheduled routines and marks done ones', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(_routine('morning', 'Morning'))
      ..seed(_routine('evening', 'Evening'));
    final steps = _FakeStepRepository();
    await steps.save(
      const RoutineStep(
        id: 'water',
        routineId: 'morning',
        order: 0,
        title: 'Water',
        durationSecs: 600,
        notes: '',
      ),
    );
    final schedules = _FakeScheduleRepository();
    await schedules.save(
      const Schedule(
        id: 'morning-daily',
        routineId: 'morning',
        timeOfDay: '00:00',
        repeatPattern: 'daily',
        active: true,
      ),
    );
    final history = _FakeHistoryRepository()
      ..seed(
        HistoryEntry(
          id: 'history-1',
          routineId: 'morning',
          startedAt: DateTime.now(),
          endedAt: DateTime.now(),
          stepsCompleted: 1,
          totalTimeSecs: 600,
        ),
      );

    await tester.pumpFlowly(
      routines: routines,
      steps: steps,
      schedules: schedules,
      history: history,
    );
    await tester.tap(find.byTooltip('Today'));
    await tester.pumpAndSettle();

    expect(find.text('12:00 AM – 12:10 AM · 10m'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    // No reminder today: listed under Anytime.
    expect(find.text('Anytime'), findsOneWidget);
    expect(find.text('Evening'), findsOneWidget);
  });

  testWidgets('a running session on disk reopens the runner on startup', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(
        Routine(
          id: 'morning',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );
    final session = _FakeSessionRepository(
      RunnerSession(
        routineId: 'morning',
        steps: const [
          RunnerStep(
            stepId: 's1',
            title: 'Hydrate',
            durationSecs: 60,
            isBreak: false,
          ),
        ],
        currentIndex: 0,
        phase: RunnerPhase.paused,
        stepEndsAtMs: 0,
        remainingSecs: 30,
        startedAtMs: DateTime.utc(2026).millisecondsSinceEpoch,
      ),
    );

    await tester.pumpFlowly(routines: routines, session: session);

    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Hydrate'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Resume'), findsOneWidget);
    expect(find.text('Build your first routine'), findsNothing);

    // Resuming must not swap the runner out for a loading spinner (the
    // startup screen used to refetch on every session change).
    await tester.tap(find.widgetWithText(OutlinedButton, 'Resume'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Pause'), findsOneWidget);

    // Ending it lands on the routine list, not a black screen: the
    // restored runner is the root page, so there is nothing to pop.
    await tester.tap(find.byTooltip('End session'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'End session'));
    await tester.pumpAndSettle();
    expect(find.text('Your routines'), findsOneWidget);
  });

  testWidgets('initial reminder routine id is consumed after startup', (
    tester,
  ) async {
    addTearDown(() => reminderRoutineRequests.value = null);
    reminderRoutineRequests.value = 'morning';
    final routines = _FakeRoutineRepository()
      ..seed(
        Routine(
          id: 'morning',
          name: 'Morning',
          color: '#0EA5A4',
          icon: 'sunny',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          isTemplate: false,
        ),
      );

    await tester.pumpFlowly(
      routines: routines,
      initialReminderRoutineId: 'morning',
    );

    expect(reminderRoutineRequests.value, isNull);
  });

  testWidgets('creates routine with a step', (tester) async {
    final routines = _FakeRoutineRepository();
    final steps = _FakeStepRepository();

    await tester.pumpFlowly(routines: routines, steps: steps);
    await tester.tap(find.text('Create routine'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Evening',
    );
    await tester.ensureVisible(find.text('Add step'));
    await tester.tap(find.text('Add step'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'Read');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    // A double tap on Save must not create the routine twice.
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect((await routines.list()).single.name, 'Evening');
    expect(
      (await steps.listByRoutine(routines.lastSavedId!)).single.title,
      'Read',
    );
  });

  testWidgets('edit routine step rows fit a phone width without overflow', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(_routine('morning', 'Morning'));
    final steps = _FakeStepRepository();
    await steps.save(
      const RoutineStep(
        id: 'long',
        routineId: 'morning',
        order: 0,
        title: 'Shower, then namaj, then lay out clothes for tomorrow',
        durationSecs: 1205,
        notes:
            'Affirmations: I am calm. I have time. One thing at a time, '
            'and every step counts.',
        isBreak: true,
        skipInShort: true,
        autoNext: true,
      ),
    );

    await tester.pumpFlowly(routines: routines, steps: steps);
    await tester.ensureVisible(find.byTooltip('More for Morning'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More for Morning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit routine'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Auto-next'), findsOneWidget);
    expect(find.text('Auto-advance steps'), findsNothing);

    // Edit and Delete live in one menu, which frees room for the text.
    const menu =
        'More for Shower, then namaj, then lay out clothes for '
        'tomorrow';
    await tester.tap(find.byTooltip(menu));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.byTooltip(menu), findsNothing);

    // Undo puts the step back in the draft.
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    expect(find.byTooltip(menu), findsOneWidget);

    // Back with unsaved edits asks first.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Edit routine'), findsNothing);
    expect(await steps.get('long'), isNotNull, reason: 'nothing was saved');
  });

  testWidgets('home dashboard shows today progress, stats and start', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(_routine('morning', 'Morning'))
      ..seed(_routine('evening', 'Evening'));
    final history = _FakeHistoryRepository()
      ..seed(
        HistoryEntry(
          id: 'history-1',
          routineId: 'morning',
          startedAt: DateTime.now().subtract(const Duration(minutes: 10)),
          endedAt: DateTime.now(),
          stepsCompleted: 2,
          totalTimeSecs: 600,
        ),
      );

    await tester.pumpFlowly(routines: routines, history: history);

    expect(find.text('DAILY GOAL'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('1 more to finish today.'), findsOneWidget);
    expect(find.text('10m'), findsOneWidget);
    expect(find.text('1 day'), findsOneWidget);
    // No steps yet, so Start stays disabled.
    final start = tester.widget<GradientIconButton>(
      find.widgetWithIcon(GradientIconButton, Icons.play_arrow_rounded).first,
    );
    expect(start.onPressed, isNull);
  });

  testWidgets('history screen lists completed sessions and stats', (
    tester,
  ) async {
    final routines = _FakeRoutineRepository()
      ..seed(_routine('morning', 'Morning'));
    final history = _FakeHistoryRepository()
      ..seed(
        HistoryEntry(
          id: 'history-1',
          routineId: 'morning',
          startedAt: DateTime.now().subtract(const Duration(minutes: 10)),
          endedAt: DateTime.now(),
          stepsCompleted: 2,
          totalTimeSecs: 600,
        ),
      );

    await tester.pumpFlowly(routines: routines, history: history);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();

    expect(find.text('History'), findsWidgets);
    // Runs tab (default): today's entry with its own duration.
    expect(find.text('Completed Morning'), findsOneWidget);
    expect(find.text('10m'), findsOneWidget);

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('Streak'), findsOneWidget);
    expect(find.text('1 day'), findsOneWidget);
    // Focus total and today's chart bubble.
    expect(find.text('10m'), findsNWidgets(2));
  });
}

Routine _routine(String id, String name) => Routine(
  id: id,
  name: name,
  color: '#0EA5A4',
  icon: 'sunny',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  isTemplate: false,
);

extension on WidgetTester {
  Future<void> pumpFlowly({
    _FakeRoutineRepository? routines,
    _FakeStepRepository? steps,
    _FakeScheduleRepository? schedules,
    _FakeHistoryRepository? history,
    SessionRepository? session,
    String? initialReminderRoutineId,
  }) async {
    // Phone-sized portrait viewport (360x800dp) like the real dashboard.
    view.physicalSize = const Size(1080, 2400);
    view.devicePixelRatio = 3;
    addTearDown(view.reset);
    await pumpWidget(
      ProviderScope(
        overrides: [
          // Real path_provider never answers in widget tests.
          mediaStoreProvider.overrideWith(
            (ref) async => MediaStore(Directory.systemTemp.path),
          ),
          routineRepositoryProvider.overrideWithValue(
            routines ?? _FakeRoutineRepository(),
          ),
          stepRepositoryProvider.overrideWithValue(
            steps ?? _FakeStepRepository(),
          ),
          scheduleRepositoryProvider.overrideWithValue(
            schedules ?? _FakeScheduleRepository(),
          ),
          historyRepositoryProvider.overrideWithValue(
            history ?? _FakeHistoryRepository(),
          ),
          sessionRepositoryProvider.overrideWithValue(
            session ?? _FakeSessionRepository(),
          ),
          settingsRepositoryProvider.overrideWithValue(
            MemorySettingsRepository(),
          ),
        ],
        child: FlowlyApp(initialReminderRoutineId: initialReminderRoutineId),
      ),
    );
    await pumpAndSettle();
  }
}

class _FakeSessionRepository implements SessionRepository {
  _FakeSessionRepository([this._stored]);

  RunnerSession? _stored;

  @override
  RunnerSession? load() => _stored;

  @override
  Future<void> save(RunnerSession session) async => _stored = session;

  @override
  Future<void> clear() async => _stored = null;
}

class _FakeRoutineRepository implements RoutineRepository {
  final _routines = <String, Routine>{};
  String? lastSavedId;

  void seed(Routine routine) => _routines[routine.id] = routine;

  @override
  Future<void> delete(String id) async {
    _routines.remove(id);
  }

  @override
  Future<Routine?> get(String id) async => _routines[id];

  @override
  Future<List<Routine>> list() async => _routines.values.toList();

  @override
  Future<void> save(Routine routine) async {
    _routines[routine.id] = routine;
    lastSavedId = routine.id;
  }
}

class _FakeStepRepository implements StepRepository {
  final _steps = <String, RoutineStep>{};

  @override
  Future<void> delete(String id) async {
    _steps.remove(id);
  }

  @override
  Future<RoutineStep?> get(String id) async => _steps[id];

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async {
    final steps = _steps.values
        .where((step) => step.routineId == routineId)
        .toList();
    steps.sort((a, b) => a.order.compareTo(b.order));
    return steps;
  }

  @override
  Future<void> save(RoutineStep step) async {
    _steps[step.id] = step;
  }
}

class _FakeScheduleRepository implements ScheduleRepository {
  final _schedules = <String, Schedule>{};

  @override
  Future<void> delete(String id) async {
    _schedules.remove(id);
  }

  @override
  Future<Schedule?> get(String id) async => _schedules[id];

  @override
  Future<List<Schedule>> listActive() async =>
      _schedules.values.where((schedule) => schedule.active).toList();

  @override
  Future<List<Schedule>> listAll() async => _schedules.values.toList();

  @override
  Future<List<Schedule>> listByRoutine(String routineId) async => _schedules
      .values
      .where((schedule) => schedule.routineId == routineId)
      .toList();

  @override
  Future<void> save(Schedule schedule) async {
    _schedules[schedule.id] = schedule;
  }
}

class _FakeHistoryRepository implements HistoryRepository {
  final _entries = <String, HistoryEntry>{};

  void seed(HistoryEntry entry) => _entries[entry.id] = entry;

  @override
  Future<void> delete(String id) async {
    _entries.remove(id);
  }

  @override
  Future<List<HistoryEntry>> list() async {
    final entries = _entries.values.toList();
    entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return entries;
  }

  @override
  Future<List<HistoryEntry>> listByRoutine(String routineId) async {
    return _entries.values
        .where((entry) => entry.routineId == routineId)
        .toList();
  }

  @override
  Future<void> save(HistoryEntry entry) async {
    _entries[entry.id] = entry;
  }
}
