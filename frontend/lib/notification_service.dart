
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final NotificationService instance =
      NotificationService._();

  NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _enabled = false;
  void beginPatientSession() {
  _enabled = true;
}

  Future<void> _queue = Future<void>.value();

  Future<T> _run<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());

    _queue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return result;
  }

  // Keep the notification channel that passed our tests.

  static const NotificationDetails _details =
      NotificationDetails(
    android: AndroidNotificationDetails(
      'mediai_reminders_v2',
      'MediAI Medication Reminders',
      channelDescription: 'Daily medication reminders',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    ),
  );

  // Initialize notification service.

  Future<void> initialize() async {
    if (_initialized) return;

    tz.initializeTimeZones();

    tz.setLocalLocation(
      tz.getLocation('Asia/Kolkata'),
    );

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(
          '@mipmap/ic_launcher',
        ),
      ),
    );

    _initialized = true;

    debugPrint('MEDIAI: Notification service initialized');
  }

  // Verify Android permissions.

  Future<void> _checkPermissions({
    required bool askPermission,
  }) async {
    final android =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (android == null) {
      throw StateError(
        'Notifications require an Android device.',
      );
    }

    if (askPermission) {
      if (await android.areNotificationsEnabled() != true) {
        await android.requestNotificationsPermission();
      }

      if (await android.canScheduleExactNotifications() != true) {
        await android.requestExactAlarmsPermission();
      }
    }

    if (await android.areNotificationsEnabled() != true ||
        await android.canScheduleExactNotifications() != true) {
      throw StateError(
        'Allow notifications and Alarms & reminders, '
        'then tap the bell again.',
      );
    }
  }

  // Cancel previously scheduled medication reminders.

  Future<void> _cancelMedicationReminders() async {
    final pending =
        await _plugin.pendingNotificationRequests();

    for (final item in pending) {
      if (item.payload == 'mediai_schedule') {
        await _plugin.cancel(id: item.id);
      }
    }
  }

  // Remove temporary diagnostic notifications.

  Future<void> _clearTestNotifications() async {
    await _plugin.cancel(id: 900000001);
    await _plugin.cancel(id: 900000002);
    await _plugin.cancel(id: 900000003);
  }

  // Synchronize daily medication schedules.

  Future<String> syncSchedules(
    List<Map<String, dynamic>> medications, {
    bool askPermission = false,
  }) {
    return _run(() async {
       if (!_enabled) {
      //if (!askPermission && !_enabled) {
        return '';
      }

      await initialize();

      try {
        await _checkPermissions(
          askPermission: askPermission,
        );
      } catch (_) {
        //_enabled = false;

        await _cancelMedicationReminders();
        await _clearTestNotifications();

        rethrow;
      }

      await _clearTestNotifications();

      final now = tz.TZDateTime.now(tz.local);

      final schedules = <String, tz.TZDateTime>{};

      for (final medicine in medications) {
        final active = medicine['active']
            ?.toString()
            .toLowerCase();

        if (active != 'true' && active != '1') {
          continue;
        }

        final scheduleId = medicine['scheduleId'];
        final time = medicine['time']?.toString() ?? '';

        final parts = time.split(':');

        if (scheduleId == null || parts.length < 2) {
          throw StateError('Invalid medication schedule.');
        }

        final hour = int.tryParse(parts[0]);
        final minute = int.tryParse(parts[1]);

        if (hour == null ||
            minute == null ||
            hour < 0 ||
            hour > 23 ||
            minute < 0 ||
            minute > 59) {
          throw StateError(
            'Invalid medication time: $time',
          );
        }

        var scheduledDate = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          now.day,
          hour,
          minute,
        );

        // If today's time has passed,
        // begin the reminder tomorrow.

        if (!scheduledDate.isAfter(now)) {
          scheduledDate = tz.TZDateTime(
            tz.local,
            now.year,
            now.month,
            now.day + 1,
            hour,
            minute,
          );
        }

        schedules[scheduleId.toString()] =
            scheduledDate;
      }

      await _cancelMedicationReminders();

      int notificationId = 10000;

      try {
        for (final entry in schedules.entries) {
          final id = notificationId++;

          await _plugin.zonedSchedule(
            id: id,
            title: 'MediAI Medication Reminder',
            body:
                'You have a scheduled reminder. '
                'Open MediAI to review your schedule.',
            scheduledDate: entry.value,
            notificationDetails: _details,
            androidScheduleMode:
                AndroidScheduleMode.exactAllowWhileIdle,
            matchDateTimeComponents:
                DateTimeComponents.time,
            payload: 'mediai_schedule',
          );

          debugPrint(
            'MEDIAI: Reminder $id scheduled '
            'at ${entry.value}',
          );
        }

        final pending =
            await _plugin.pendingNotificationRequests();

        final count = pending
            .where(
              (item) => item.payload == 'mediai_schedule',
            )
            .length;

        if (count != schedules.length) {
          throw StateError(
            'Reminder count mismatch. Please retry.',
          );
        }

       // _enabled = true;

        final nextTimes = schedules.values.toList()
          ..sort((a, b) => a.compareTo(b));

        debugPrint(
          'MEDIAI: $count daily reminders pending.',
        );

        if (nextTimes.isEmpty) {
          return 'No active medication reminders.';
        }

        return '$count daily reminder(s) scheduled.\n'
            'Next reminder: ${nextTimes.first}';
      } catch (e) {
        //_enabled = false;

        await _cancelMedicationReminders();

        debugPrint(
          'MEDIAI: Reminder scheduling failed: $e',
        );

        rethrow;
      }
    });
  }

  // Remove reminders when the patient logs out.

  Future<void> clearReminders() {
    _enabled = false;

    return _run(() async {
      await initialize();

      await _plugin.cancelAll();

      _enabled = false;

      debugPrint(
        'MEDIAI: All reminders cancelled.',
      );
    });
  }
}
