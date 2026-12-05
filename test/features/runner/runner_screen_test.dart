import 'package:flowly/core/theme/app_theme.dart';
import 'package:flowly/data/models/routine_step.dart';
import 'package:flowly/data/repositories/providers.dart';
import 'package:flowly/data/repositories/session_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/features/runner/runner_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

  Future<void> pumpRunner(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stepRepositoryProvider.overrideWithValue(_FakeStepRepository(steps)),
          sessionRepositoryProvider.overrideWithValue(
            _InMemorySessionRepository(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RunnerScreen(
            routineId: 'routine-1',
            routineName: 'Morning',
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

  testWidgets('Skip step advances to the next step title', (tester) async {
    await pumpRunner(tester);
    expect(find.text('Hydrate'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Skip step'));
    await tester.pump();

    expect(find.text('Stretch'), findsOneWidget);
    expect(find.text('Hydrate'), findsNothing);
  });
}
