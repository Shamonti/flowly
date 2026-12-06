import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'runner_notification_actions.dart';
import 'runner_task_handler.dart';

/// Thin wrapper around [FlutterForegroundTask] for the runner's persistent
/// notification. Only called from Android (gated by the caller), so this
/// never touches a platform channel from tests or other platforms.
class RunnerForegroundService {
  RunnerForegroundService._();

  static bool _initialized = false;

  static void _ensureInit() {
    if (_initialized) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'flowly.runner',
        channelName: 'Routine timer',
        channelDescription:
            'Shows the running routine timer with pause/skip controls.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      ),
    );
    _initialized = true;
  }

  /// Shows a plain-language rationale before the OS permission prompt, only
  /// when notifications aren't already granted.
  static Future<void> requestPermissionWithRationale(
    BuildContext context,
  ) async {
    final status = await FlutterForegroundTask.checkNotificationPermission();
    if (status == NotificationPermission.granted) return;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Allow notifications?'),
        content: const Text(
          'Flowly shows a notification with Pause/Done/Skip controls while a '
          'routine timer is running.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    await FlutterForegroundTask.requestNotificationPermission();
  }

  static Future<void> start({
    required String title,
    required String text,
    required bool paused,
  }) async {
    _ensureInit();
    final buttons = _buttons(paused);
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
        notificationButtons: buttons,
      );
    } else {
      await FlutterForegroundTask.startService(
        serviceTypes: const [ForegroundServiceTypes.specialUse],
        notificationTitle: title,
        notificationText: text,
        notificationButtons: buttons,
        callback: runnerForegroundCallback,
      );
    }
  }

  static Future<void> stop() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
  }

  /// Reads and clears any notification-button action that was persisted
  /// because the main isolate was dead when it was pressed. Call once on
  /// (re)attach so a pause/skip tapped while killed still applies.
  static Future<String?> consumePendingAction() async {
    final action = await FlutterForegroundTask.getData<String>(
      key: RunnerNotificationActions.pendingActionKey,
    );
    if (action != null) await clearPendingAction();
    return action;
  }

  static Future<void> clearPendingAction() => FlutterForegroundTask.removeData(
    key: RunnerNotificationActions.pendingActionKey,
  );

  static List<NotificationButton> _buttons(bool paused) => [
    NotificationButton(
      id: paused
          ? RunnerNotificationActions.resume
          : RunnerNotificationActions.pause,
      text: paused ? 'Resume' : 'Pause',
    ),
    const NotificationButton(id: RunnerNotificationActions.done, text: 'Done'),
    const NotificationButton(id: RunnerNotificationActions.skip, text: 'Skip'),
    // Android shows at most 3 buttons; tapping the notification body opens
    // the app (onNotificationPressed), so Open isn't needed here.
  ];
}
