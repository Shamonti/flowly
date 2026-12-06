import 'dart:async';

import 'package:flowly/services/runner_notification_actions.dart';
import 'package:flowly/services/runner_task_handler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pending notification action is saved before it is sent live', () async {
    final events = <String>[];
    final saveCompleter = Completer<void>();

    final future = saveRunnerPendingActionThenSend(
      RunnerNotificationActions.skip,
      saveData: ({required key, required value}) async {
        events.add('save-start:$value');
        await saveCompleter.future;
        events.add('save-done:$value');
        return true;
      },
      sendDataToMain: (data) => events.add('send:$data'),
    );

    await Future<void>.delayed(Duration.zero);
    expect(events, [contains('save-start')]);

    saveCompleter.complete();
    await future;

    expect(events, [
      'save-start:${RunnerNotificationActions.skip}',
      'save-done:${RunnerNotificationActions.skip}',
      'send:${RunnerNotificationActions.skip}',
    ]);
  });

  test('Done is persisted durably like pause/skip', () async {
    final events = <String>[];
    await saveRunnerPendingActionThenSend(
      RunnerNotificationActions.done,
      saveData: ({required key, required value}) async {
        events.add('save:$key=$value');
        return true;
      },
      sendDataToMain: (data) => events.add('send:$data'),
    );
    expect(events, [
      'save:${RunnerNotificationActions.pendingActionKey}='
          '${RunnerNotificationActions.done}',
      'send:${RunnerNotificationActions.done}',
    ]);
  });
}
