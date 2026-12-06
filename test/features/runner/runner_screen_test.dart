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
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_settings_repository.dart';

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

void main() {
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
    bool autoNext = true,
    Set<String>? onlyStepIds,
    Map<String, bool> flags = const {},
    List<RoutineStep>? stepsOverride,
  }) async {
    history = _MemoryHistoryRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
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
          home: RunnerScreen(
            routineId: 'routine-1',
            routineName: 'Morning',
            autoNext: autoNext,
            onlyStepIds: onlyStepIds,
          ),
        ),
      ),
    );
    // Flush the post-frame callback that starts the session (async step load).
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows Pause and Skip step at least 56dp tall', (tester) async {
    await pumpRunner(tester);

    expect(find.text('Hydrate'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Pause'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Skip step'), findsOneWidget);
    expect(find.text('Next up: Stretch'), findsOneWidget);

    final pauseSize = tester.getSize(
      find.widgetWithText(FilledButton, 'Pause'),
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

  testWidgets('auto-advance off shows a Done button that advances', (
    tester,
  ) async {
    await pumpRunner(tester, autoNext: false);
    expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Pause'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pump();
    expect(find.text('Stretch'), findsOneWidget);
  });

  testWidgets('finishing shows the summary and saves a mood', (tester) async {
    await pumpRunner(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip step'));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Finish'));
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
