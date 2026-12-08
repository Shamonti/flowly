import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show ValueNotifier, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/models/schedule.dart';
import '../data/repositories/schedule_repository.dart';
import 'schedule_calculator.dart';

const _channelId = 'flowly_reminders';
const _channelName = 'Flowly reminders';

final reminderRoutineRequests = ValueNotifier<String?>(null);
final reminderNavigatorKey = GlobalKey<NavigatorState>();

bool get _isAndroid => !kIsWeb && Platform.isAndroid;

/// Stable across runs (String.hashCode is not): FNV-1a 32-bit over UTF-16
/// units, 24 bits kept, 8 slots per schedule (0 = daily, 1..7 = weekday).
@visibleForTesting
int scheduleNotificationId(String scheduleId, int slot) {
  var hash = 0x811c9dc5;
  for (final unit in scheduleId.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return (hash & 0x0FFFFFF) * 8 + slot;
}

class ReminderScheduler {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static var _notificationsReady = false;

  static Future<void> initialize({String? initialRoutineId}) async {
    if (!_isAndroid) return;
    await ensureNotificationsInitialized();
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

  static Future<void> ensureNotificationsInitialized({
    bool requestPermission = true,
  }) async {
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
    if (requestPermission) {
      await androidPlugin?.requestNotificationsPermission();
    }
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
    if (!_isAndroid) return;
    await ensureNotificationsInitialized();
    await cancel(schedule.id); // the pattern may have changed
    if (!schedule.active) return;
    final now = DateTime.now();
    final daily = schedule.repeatPattern == 'daily';
    for (var weekday = daily ? 0 : 1; weekday <= (daily ? 0 : 7); weekday++) {
      if (!daily &&
          !scheduleFiresOn(schedule.repeatPattern, _weekday(weekday))) {
        continue;
      }
      final fireAt = nextScheduleFire(
        daily
            ? schedule
            : Schedule(
                id: schedule.id,
                routineId: schedule.routineId,
                timeOfDay: schedule.timeOfDay,
                repeatPattern: 'days:$weekday',
                active: true,
              ),
        now,
      );
      await _zoned(
        id: scheduleNotificationId(schedule.id, weekday),
        scheduledDate: tz.TZDateTime.from(fireAt, tz.UTC),
        matchDateTimeComponents: daily
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfWeekAndTime,
        payload: schedule.routineId,
      );
    }
  }

  static Future<void> _zoned({
    required int id,
    required tz.TZDateTime scheduledDate,
    DateTimeComponents? matchDateTimeComponents,
    String? payload,
    String title = 'Routine reminder',
    String body = 'Time to start your routine.',
    int? timeoutAfter,
  }) async {
    Future<void> go(AndroidScheduleMode mode) => _notifications.zonedSchedule(
      id: id,
      title: title,
      body: body,
      // shortcut: UTC-anchored repeats drift 1 h across DST, switch to flutter_timezone + tz.local if a DST zone is ever used.
      scheduledDate: scheduledDate,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          importance: Importance.high,
          priority: Priority.high,
          timeoutAfter: timeoutAfter,
        ),
      ),
      androidScheduleMode: mode,
      matchDateTimeComponents: matchDateTimeComponents,
      payload: payload,
    );
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException {
      // On API 31/32 the user can revoke the exact-alarm permission.
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// A date with the given weekday (2026-01-05 is a Monday).
  static DateTime _weekday(int weekday) => DateTime(2026, 1, 4 + weekday);

  static Future<void> cancel(String scheduleId) async {
    if (!_isAndroid) return;
    await ensureNotificationsInitialized();
    for (var slot = 0; slot < 8; slot++) {
      await _notifications.cancel(id: scheduleNotificationId(scheduleId, slot));
    }
  }

  /// Base id: the show-now nudge, with the scheduled +1/+5/+10 ones at +1..+3.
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

  /// Exact "N min over" nudges at each of [marksSecs] after the step ends, so
  /// they fire even when the app is backgrounded or killed. Marks already in
  /// the past are skipped; ids use at most the 3 slots [cancelNudge] clears.
  static Future<void> scheduleOvertimeNudges(
    String routineName,
    String stepTitle,
    DateTime stepEndsAt,
    List<int> marksSecs,
  ) async {
    if (!_isAndroid) return;
    try {
      await ensureNotificationsInitialized();
      final now = DateTime.now();
      for (var i = 0; i < marksSecs.length; i++) {
        final at = stepEndsAt.add(Duration(seconds: marksSecs[i]));
        if (!at.isAfter(now)) continue;
        await _zoned(
          id: _nudgeId + 1 + i,
          scheduledDate: tz.TZDateTime.from(at, tz.UTC),
          title: routineName,
          body: '$stepTitle · ${marksSecs[i] ~/ 60} min over',
          timeoutAfter: 4 * 60 * 1000,
        );
      }
    } catch (_) {
      // Best effort: the in-app alerts still fire while the app is open.
    }
  }

  static Future<void> cancelNudge() async {
    if (!_isAndroid) return;
    try {
      // Also runs in the foreground-service isolate (no Activity), so it
      // must not ask for the notification permission.
      await ensureNotificationsInitialized(requestPermission: false);
      for (var i = 0; i <= 3; i++) {
        await _notifications.cancel(id: _nudgeId + i);
      }
    } catch (_) {}
  }
}
