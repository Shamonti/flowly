import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import '../data/local/hive_bootstrap.dart';
import '../data/models/schedule.dart';
import '../data/repositories/schedule_repository.dart';
import 'schedule_calculator.dart';

const _reminderTaskName = 'flowly.reminder';
const _channelId = 'flowly_reminders';
const _channelName = 'Flowly reminders';

final reminderRoutineRequests = ValueNotifier<String?>(null);
final reminderNavigatorKey = GlobalKey<NavigatorState>();

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

@pragma('vm:entry-point')
void scheduleCallbackDispatcher() {
  Workmanager().executeTask((_, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final boxes = await HiveBootstrap().init();
    final repository = HiveScheduleRepository(boxes.schedules);
    final id = inputData?['scheduleId'] as String?;
    if (id == null) return true;

    final schedule = await repository.get(id);
    if (schedule == null || !schedule.active) return true;
    await ReminderScheduler.ensureNotificationsInitialized();
    await ReminderScheduler.showReminder(schedule);
    await ReminderScheduler.schedule(schedule);
    await boxes.close();
    return true;
  });
}

class ReminderScheduler {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static var _notificationsReady = false;

  static Future<void> initialize({String? initialRoutineId}) async {
    if (!_isAndroid) return;
    await ensureNotificationsInitialized();
    await Workmanager().initialize(scheduleCallbackDispatcher);
    if (initialRoutineId != null) {
      reminderRoutineRequests.value = initialRoutineId;
    }
  }

  static Future<String?> consumeLaunchRoutineId() async {
    if (!_isAndroid) return null;
    await ensureNotificationsInitialized();
    final details = await _notifications.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return details?.notificationResponse?.payload;
  }

  static Future<void> ensureNotificationsInitialized() async {
    if (_notificationsReady) return;
    // A monochrome drawable: an adaptive launcher mipmap shows as a blank
    // square in the status bar.
    const android = AndroidInitializationSettings('@drawable/ic_stat_flowly');
    await _notifications.initialize(
      settings: const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: (response) {
        reminderRoutineRequests.value = response.payload;
      },
    );
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.requestNotificationsPermission();
    _notificationsReady = true;
  }

  static Future<void> rescheduleAll(ScheduleRepository repository) async {
    if (!_isAndroid) return;
    for (final item in await repository.listActive()) {
      await schedule(item);
    }
  }

  static Future<void> rescheduleRoutine(
    ScheduleRepository repository,
    String routineId,
  ) async {
    if (!_isAndroid) return;
    for (final schedule in await repository.listByRoutine(routineId)) {
      if (schedule.active) {
        await ReminderScheduler.schedule(schedule);
      } else {
        await cancel(schedule.id);
      }
    }
  }

  static Future<void> schedule(Schedule schedule) async {
    if (!_isAndroid || !schedule.active) return;
    final fireAt = nextScheduleFire(schedule, DateTime.now());
    final delay = fireAt.difference(DateTime.now());
    await Workmanager().registerOneOffTask(
      schedule.id,
      _reminderTaskName,
      existingWorkPolicy: ExistingWorkPolicy.replace,
      initialDelay: delay.isNegative ? Duration.zero : delay,
      inputData: {'scheduleId': schedule.id},
    );
  }

  static Future<void> cancel(String scheduleId) async {
    if (!_isAndroid) return;
    await Workmanager().cancelByUniqueName(scheduleId);
  }

  /// One fixed id: each overtime nudge replaces the last.
  static const _nudgeId = 0x464c4f57;

  /// Heads-up "time's up / N min over" during a run. The timer notification
  /// can't alert (onlyAlertOnce), and the voice is silent when muted.
  static Future<void> showNudge(String title, String body) async {
    if (!_isAndroid) return;
    try {
      await ensureNotificationsInitialized();
      await _notifications.show(
        id: _nudgeId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            importance: Importance.high,
            priority: Priority.high,
            timeoutAfter: 4 * 60 * 1000,
          ),
        ),
      );
    } catch (_) {
      // Best effort: the voice and timer notification still say time's up.
    }
  }

  static Future<void> cancelNudge() async {
    if (!_isAndroid || !_notificationsReady) return;
    try {
      await _notifications.cancel(id: _nudgeId);
    } catch (_) {}
  }

  static Future<void> showReminder(Schedule schedule) async {
    await _notifications.show(
      id: schedule.id.hashCode,
      title: 'Routine reminder',
      body: 'Time to start your routine.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: schedule.routineId,
    );
  }
}
