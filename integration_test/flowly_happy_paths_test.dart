import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flowly/app.dart';
import 'package:flowly/data/local/hive_bootstrap.dart';
import 'package:flowly/data/repositories/history_repository.dart';
import 'package:flowly/data/repositories/providers.dart';
import 'package:flowly/data/repositories/routine_repository.dart';
import 'package:flowly/data/repositories/schedule_repository.dart';
import 'package:flowly/data/repositories/session_repository.dart';
import 'package:flowly/data/repositories/step_repository.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/features/runner/session_controller.dart';
import 'package:flowly/services/backup_service.dart';
import 'package:flowly/services/delete_all_service.dart';
import 'package:flowly/services/import_validator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';

class _FakeSecureKeyStore implements SecureKeyStore {
  String? value;

  @override
  Future<String?> readHiveKey() async => value;

  @override
  Future<void> writeHiveKey(String key) async => value = key;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late FlowlyBoxes boxes;
  late HiveRoutineRepository routines;
  late HiveStepRepository steps;
  late HiveScheduleRepository schedules;
  late HiveHistoryRepository history;
  late HiveSessionRepository sessions;

  Future<void> pumpFlowly(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [flowlyBoxesProvider.overrideWithValue(boxes)],
        child: const FlowlyApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> addStep(
    WidgetTester tester,
    String title,
    String durationSecs,
  ) async {
    await tester.tap(find.text('Add step'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Title'), title);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Duration (m:ss)'),
      durationSecs,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('flowly_integration_test_');
    boxes = await HiveBootstrap(keyStore: _FakeSecureKeyStore())
        .init(path: dir.path);
    routines = HiveRoutineRepository(boxes.routines);
    steps = HiveStepRepository(boxes.steps);
    schedules = HiveScheduleRepository(boxes.schedules);
    history = HiveHistoryRepository(boxes.history);
    sessions = HiveSessionRepository(boxes.meta);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  testWidgets('create run history export clear import restore', (tester) async {
    await pumpFlowly(tester);

    await tester.tap(find.text('Create routine'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Flow Test',
    );
    await addStep(tester, 'Brush', '1');
    await addStep(tester, 'Rinse', '1');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final routine = (await routines.list()).single;
    final savedSteps = await steps.listByRoutine(routine.id);
    expect(savedSteps.map((step) => step.title), ['Brush', 'Rinse']);

    final container = ProviderContainer(
      overrides: [flowlyBoxesProvider.overrideWithValue(boxes)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(sessionControllerProvider.notifier);
    notifier.start(
      routine.id,
      savedSteps
          .map(
            (step) => RunnerStep(
              stepId: step.id,
              title: step.title,
              durationSecs: step.durationSecs,
              isBreak: step.isBreak,
            ),
          )
          .toList(),
    );
    notifier.skip();
    notifier.skip();
    await tester.pump();
    expect((await history.list()).single.stepsCompleted, 2);

    await pumpFlowly(tester);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Completed ${routine.name}'), findsOneWidget);

    final backup = BackupService(
      routineRepository: routines,
      stepRepository: steps,
      scheduleRepository: schedules,
      historyRepository: history,
    );
    final export = await backup.buildExportMap();
    await DeleteAllService(
      boxes: boxes,
      scheduleRepository: schedules,
      sessionRepository: sessions,
    ).run();
    expect(await routines.list(), isEmpty);

    final result = validateImport(
      Uint8List.fromList(utf8.encode(jsonEncode(export))),
    );
    expect(result.ok, isTrue);
    expect(await backup.commitImport(result.bundle!), 1);

    await pumpFlowly(tester);
    expect(find.text('Flow Test'), findsOneWidget);
    expect(find.textContaining('2 steps'), findsOneWidget);
  });
}
