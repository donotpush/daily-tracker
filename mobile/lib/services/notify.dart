import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/models.dart';
import '../util/format.dart';

/// One scheduled notification: "fasting goal reached".
class Notifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _fastGoalId = 1;
  static bool _ready = false;

  static Future<void> init(String timeZoneId) async {
    try {
      tzdata.initializeTimeZones();
      try {
        tz.setLocalLocation(tz.getLocation(timeZoneId));
      } catch (_) {
        tz.setLocalLocation(tz.UTC);
      }
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Schedule (or clear) the goal notification for the running fast.
  static Future<void> syncFast(Fast? active) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _fastGoalId);
      if (active == null) return;
      final at = active.goalAt;
      if (!at.isAfter(DateTime.now())) return;
      await _plugin.zonedSchedule(
        id: _fastGoalId,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'fast_goal',
            'Fasting goal',
            channelDescription: 'Tells you when your fasting goal is reached',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: 'Fasting goal reached',
        body: 'You have fasted ${hoursLabel(active.targetHours)} hours. Nice work!',
      );
    } catch (e) {
      debugPrint('Scheduling notification failed: $e');
    }
  }
}
