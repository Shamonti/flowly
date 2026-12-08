import 'package:flowly/core/clock.dart';
import 'package:flowly/core/theme/app_theme.dart';
import 'package:flowly/data/models/history_entry.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/data/repositories/providers.dart';
import 'package:flowly/data/repositories/session_repository.dart';
import 'package:flowly/data/repositories/settings_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/features/runner/runner_screen.dart';
import 'package:flowly/services/voice_guide.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_settings_repository.dart';

class _TestClock implements Clock {
  _TestClock(this.current);
  DateTime current;

  @override
  DateTime now() => current;
}

class _FakeStepRepository implements StepRepository {
  _FakeStepRepository(this._steps);
  final List<RoutineStep> _steps;

  @override
  Future<void> delete(String id) async {}

  @override
  Future<RoutineStep?> get(String id) async => null;

  @override
  Future<List<RoutineStep>> listByRoutine(String routineId) async => _steps;

  @override
  Future<void> save(RoutineStep step) async {}
}

class _InMemorySessionRepository implements SessionRepository {
  RunnerSession? _stored;

  @override
  RunnerSession? load() => _stored;

  @override
  Future<void> save(RunnerSession session) async => _stored = session;

  @override
  Future<void> clear() async => _stored = null;
}

class _MemoryHistoryRepository implements HistoryRepository {
  final entries = <HistoryEntry>[];

  @override
  Future<List<HistoryEntry>> list() async => entries;

  @override
  Future<List<HistoryEntry>> listByRoutine(String routineId) async =>
      entries.where((e) => e.routineId == routineId).toList();

  @override
  Future<void> save(HistoryEntry entry) async {
    entries.removeWhere((e) => e.id == entry.id);
    entries.add(entry);
  }

  @override
  Future<void> delete(String id) async =>
      entries.removeWhere((e) => e.id == id);
}

class _CountingVoice implements VoiceGuide {
  var timeUps = 0;

  @override
  Future<void> announce(RunnerStep step) async {}

  @override
  Future<void> timeUp(RunnerStep step) async => timeUps++;

  @override
  Future<void> stop() async {}
}

void main() {
  test('overtimeMark counts the marks reached', () {
    const cases = {0: 0, 59: 0, 60: 1, 299: 1, 300: 2, 599: 2, 600: 3, 3600: 3};
    cases.forEach((secs, mark) => expect(overtimeMark(secs), mark));
  });

  final steps = [
    const RoutineStep(
      id: 'step-1',
      routineId: 'routine-1',
      order: 0,
      title: 'Hydrate',
      durationSecs: 60,
      notes: '',
    ),
    const RoutineStep(
      id: 'step-2',
      routineId: 'routine-1',
      order: 1,
      title: 'Stretch',
      durationSecs: 30,
      notes: '',
    ),
  ];

  late _MemoryHistoryRepository history;

  Future<void> pumpRunner(
    WidgetTester tester, {
    Set<String>? onlyStepIds,
    Map<String, bool> flags = const {},
    List<RoutineStep>? stepsOverride,
    Clock? clock,
    VoiceGuide? voice,
    bool pushed = false,
  }) async {
    history = _MemoryHistoryRepository();
    final runner = RunnerScreen(
      routineId: 'routine-1',
      routineName: 'Morning',
      onlyStepIds: onlyStepIds,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (clock != null) clockProvider.overrideWithValue(clock),
          if (voice != null) voiceGuideProvider.overrideWithValue(voice),
          stepRepositoryProvider.overrideWithValue(
            _FakeStepRepository(stepsOverride ?? steps),
          ),
          sessionRepositoryProvider.overrideWithValue(
            _InMemorySessionRepository(),
          ),
          historyRepositoryProvider.overrideWithValue(history),
          settingsRepositoryProvider.overrideWithValue(
            MemorySettingsRepository(flags: flags),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: pushed
              ? Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => runner)),
                    child: const Text('open'),
                  ),
                )
              : runner,
        ),
      ),
    );
    if (pushed) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }
    // Flush the post-frame callback that starts the session (async step load).
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows Pause, Done and Skip step at least 56dp tall', (
    tester,
  ) async {
    await pumpRunner(tester);

    expect(find.text('Hydrate'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Pause'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Skip step'), findsOneWidget);
    expect(find.text('Next up: Stretch'), findsOneWidget);

    final pauseSize = tester.getSize(
      find.widgetWithText(OutlinedButton, 'Pause'),
    );
    final skipSize = tester.getSize(
      find.widgetWithText(OutlinedButton, 'Skip step'),
    );
    expect(pauseSize.height, greaterThanOrEqualTo(56));
    expect(skipSize.height, greaterThanOrEqualTo(56));
  });

  testWidgets('short version runs only the picked steps and shows end time', (
    tester,
  ) async {
    await pumpRunner(
      tester,
      onlyStepIds: {'step-1', 'step-2'},
      stepsOverride: [
        steps[0],
        const RoutineStep(
          id: 'step-skip',
          routineId: 'routine-1',
          order: 1,
          title: 'Meditation',
          durationSecs: 360,
          notes: '',
          skipInShort: true,
        ),
        steps[1],
      ],
    );

    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('Next up: Stretch'), findsOneWidget);
    expect(find.textContaining('Ends at '), findsOneWidget);
  });

  testWidgets('Skip step advances to the next step title', (tester) async {
    await pumpRunner(tester);
    expect(find.text('Hydrate'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip step'));
    await tester.pump();

    expect(find.text('Stretch'), findsOneWidget);
    expect(find.text('Hydrate'), findsNothing);
  });

  testWidgets('Move to end is offered mid-run, not on the last step', (
    tester,
  ) async {
    await pumpRunner(tester);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Move to end'), findsOneWidget);
    await tester.tap(find.text('Move to end'));
    await tester.pumpAndSettle();
    expect(find.text('Hydrate'), findsNothing);
    expect(find.text('Stretch'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpRunner(
      tester,
      stepsOverride: [
        const RoutineStep(
          id: 'n',
          routineId: 'routine-1',
          order: 0,
          title: 'Hydrate',
          durationSecs: 60,
          notes: '',
        ),
      ],
    );
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Skip this step'), findsOneWidget);
    expect(find.text('Move to end'), findsNothing);
  });

  testWidgets('shows step notes under the title', (tester) async {
    await pumpRunner(
      tester,
      stepsOverride: [
        const RoutineStep(
          id: 'n',
          routineId: 'routine-1',
          order: 0,
          title: 'Hydrate',
          durationSecs: 60,
          notes: 'Big glass of water',
        ),
      ],
    );
    expect(find.text('Big glass of water'), findsOneWidget);
    expect(find.text('Last step'), findsOneWidget);
  });

  testWidgets('Undo after skip returns to the skipped step', (tester) async {
    await pumpRunner(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip step'));
    // Let the snackbar slide in before tapping its action.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Stretch'), findsOneWidget);

    // Small test surface puts the snackbar below the fold; fire it directly.
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pump();
    expect(find.text('Hydrate'), findsOneWidget);
  });

  testWidgets('Done advances to the next step', (tester) async {
    await pumpRunner(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pump();
    expect(find.text('Stretch'), findsOneWidget);
  });

  testWidgets('a step counts up in red after time runs out', (tester) async {
    final clock = _TestClock(DateTime(2026, 1, 1, 9));
    await pumpRunner(tester, clock: clock);

    clock.current = clock.current.add(const Duration(seconds: 75));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Hydrate'), findsOneWidget, reason: 'did not advance');
    expect(find.text('+00:15'), findsOneWidget);
    expect(find.text("Time's up"), findsOneWidget);
    expect(find.text('Notify again'), findsOneWidget);
    await tester.tap(find.text('Notify again'));
    await tester.pump();
  });

  testWidgets(
    'time up repeats at +1, +5, +10 min of overtime, not when paused',
    (tester) async {
      final clock = _TestClock(DateTime(2026, 1, 1, 9));
      final voice = _CountingVoice();
      await pumpRunner(tester, clock: clock, voice: voice);

      Future<void> advance(int secs) async {
        clock.current = clock.current.add(Duration(seconds: secs));
        await tester.pump(const Duration(seconds: 1));
      }

      await advance(61); // 1 s over
      expect(voice.timeUps, 1);
      await advance(59); // 1 min over
      expect(voice.timeUps, 2);
      await advance(100); // 160 s over: same window
      expect(voice.timeUps, 2);
      await advance(140); // 5 min over
      expect(voice.timeUps, 3);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Pause'));
      await tester.pump();
      await advance(400); // paused: overtime frozen, no nag
      expect(voice.timeUps, 3);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Resume'));
      await tester.pump();
      await advance(300); // 10 min over after resume
      expect(voice.timeUps, 4);
      await advance(600); // no alerts after the last mark
      expect(voice.timeUps, 4);

      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pump();
      await advance(5); // next step, still in time
      expect(voice.timeUps, 4);
    },
  );

  testWidgets('back on the summary leaves without the end-session dialog', (
    tester,
  ) async {
    await pumpRunner(tester, stepsOverride: [steps.first], pushed: true);
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.text('Routine complete'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('End session?'), findsNothing);
    expect(find.byType(RunnerScreen), findsNothing);
  });

  testWidgets('the time chip adds and removes a minute', (tester) async {
    await pumpRunner(tester, clock: _TestClock(DateTime(2026, 1, 1, 9)));
    expect(find.text('1m'), findsOneWidget);

    await tester.tap(find.byTooltip('One minute more'));
    await tester.pump();
    expect(find.text('2m'), findsOneWidget);
    expect(find.text('02:00'), findsOneWidget);

    await tester.tap(find.byTooltip('One minute less'));
    await tester.pump();
    expect(find.text('1m'), findsOneWidget);
  });

  testWidgets('Rearrange reorders the steps still to come', (tester) async {
    await pumpRunner(
      tester,
      stepsOverride: [
        ...steps,
        const RoutineStep(
          id: 'step-3',
          routineId: 'routine-1',
          order: 2,
          title: 'Plan',
          durationSecs: 45,
          notes: '',
        ),
      ],
    );
    expect(find.text('Next up: Stretch'), findsOneWidget);

    await tester.tap(find.text('Rearrange'));
    await tester.pumpAndSettle();
    final sheet = find.byType(ReorderableListView);
    expect(sheet, findsOneWidget);
    tester.widget<ReorderableListView>(sheet).onReorderItem!(
      1,
      0,
    ); // Plan before Stretch.
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Next up: Plan'), findsOneWidget);
  });

  testWidgets('finishing shows the summary and saves a mood', (tester) async {
    await pumpRunner(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip step'));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip & finish'));
    await tester.pumpAndSettle();

    expect(find.text('Routine complete'), findsOneWidget);
    expect(find.text('How did it feel?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Run again'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Great'));
    await tester.pumpAndSettle();
    expect(find.text('Saved: Great'), findsOneWidget);
    expect(history.entries.single.detailJson, contains('"mood":5'));

    await tester.tap(find.widgetWithText(FilledButton, 'Run again'));
    await tester.pump();
    expect(find.text('Hydrate'), findsOneWidget);
  });

  testWidgets('breathing warm-up plays first and can be skipped', (
    tester,
  ) async {
    await pumpRunner(tester, flags: {FlowlySettingsKeys.breathingIntro: true});
    expect(find.text('Breathe in'), findsOneWidget);
    expect(find.text('Hydrate'), findsNothing);

    await tester.tap(find.text('Skip warm-up'));
    await tester.pump();
    expect(find.text('Hydrate'), findsOneWidget);
  });
}
