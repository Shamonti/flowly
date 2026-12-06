import 'dart:async' show unawaited;

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'runner_notification_actions.dart';

/// Entry point for the background isolate that hosts the foreground
/// service. Must stay top-level so the platform side can look it up.
@pragma('vm:entry-point')
void runnerForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_RunnerTaskHandler());
}

/// Relays notification taps back to the UI isolate via
/// [FlutterForegroundTask.sendDataToMain]; the actual pause/skip logic
/// lives in [SessionController] on the UI side.
class _RunnerTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) {
    if (id == RunnerNotificationActions.pause ||
        id == RunnerNotificationActions.resume ||
        id == RunnerNotificationActions.skip ||
        id == RunnerNotificationActions.done) {
      // Save before live delivery so a live clear cannot race a late write.
      unawaited(saveRunnerPendingActionThenSend(id));
      return;
    }
    FlutterForegroundTask.sendDataToMain(id);
    if (id == RunnerNotificationActions.open) {
      FlutterForegroundTask.launchApp();
    }
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }
}

Future<void> saveRunnerPendingActionThenSend(
  String id, {
  Future<bool> Function({required String key, required Object value}) saveData =
      FlutterForegroundTask.saveData,
  void Function(Object data) sendDataToMain =
      FlutterForegroundTask.sendDataToMain,
}) async {
  try {
    await saveData(key: RunnerNotificationActions.pendingActionKey, value: id);
  } finally {
    sendDataToMain(id);
  }
}
