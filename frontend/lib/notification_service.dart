import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'offline_service.dart' show DoseStore;

class AndroidReminders {
  final _plugin = FlutterLocalNotificationsPlugin();

  Future<void> initialize() async {
    final ok = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    if (ok != true) throw StateError('Notification initialization failed.');
  }

  Future<bool> permissions(bool ask) async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return false;
    if (ask && await android.areNotificationsEnabled() != true) {
      await android.requestNotificationsPermission();
    }
    if (await android.areNotificationsEnabled() != true) return false;
    if (ask && await android.canScheduleExactNotifications() != true) {
      await android.requestExactAlarmsPermission();
    }
    return await android.canScheduleExactNotifications() == true;
  }

  Future<Map<int, String?>> pending() async => {
        for (final item in await _plugin.pendingNotificationRequests())
          item.id: item.payload,
      };

  Future<void> cancel(int id) => _plugin.cancel(id: id);
  Future<void> clear() => _plugin.cancelAll();

  Future<void> schedule(int id, tz.TZDateTime date, String payload) =>
      _plugin.zonedSchedule(
        id: id,
        title: 'MediAI Medication Reminder',
        body:
            'You have a scheduled reminder. Open MediAI to review your schedule.',
        scheduledDate: date,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'mediai_reminders_v2',
            'MediAI Medication Reminders',
            channelDescription: 'Daily medication reminders',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: payload,
      );

  Future<void> scheduleAppointment(
          int id, tz.TZDateTime date, String payload) =>
      _plugin.zonedSchedule(
        id: id,
        title: 'MediAI Appointment Reminder',
        body: 'You have an upcoming appointment. Open MediAI for details.',
        scheduledDate: date,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'mediai_reminders_v2',
            'MediAI Reminders',
            channelDescription: 'Medication and appointment reminders',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payload,
      );
}

class NotificationService {
  static final instance = NotificationService(AndroidReminders());
  NotificationService(this._device, {DoseStore? appointmentStore})
      : _appointmentStore = appointmentStore ?? DoseStore();
  final AndroidReminders _device;
  final DoseStore _appointmentStore;
  static const _legacy = 'mediai_schedule';
  static const _prefix = 'mediai_schedule:v2:';
  static const _diagnostics = {900000001, 900000002, 900000003};
  static const _appointmentPrefix = 'mediai_appointment:v1:';
  static const appointmentIntervals = {15, 30, 60, 1440};
  static const warningText = 'Reminders unconfirmed. Alerts may be missing, '
      'outdated or duplicated. Check your schedule and tap the bell to retry.';
  final warning = ValueNotifier<String?>(null);
  final appointmentWarning = ValueNotifier<String?>(null);
  bool _initialized = false;
  bool _enabled = false;
  String? _patientId;
  bool _rearm = true;
  Future<void> _queue = Future<void>.value();

  Future<T> _run<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object e, StackTrace s) {});
    return result;
  }

  void beginPatientSession([String? patientId]) {
    _enabled = true;
    _patientId = patientId;
    appointmentWarning.value = null;
    _rearm = true;
  }

  bool _ownsPatient(String patientId) =>
      _enabled && patientId.isNotEmpty && _patientId == patientId;

  void reportUnavailable() {
    if (_enabled) warning.value ??= warningText;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    await _device.initialize();
    _initialized = true;
  }

  List<tz.TZDateTime> _validate(List<Map<String, dynamic>> medicines) {
    final now = tz.TZDateTime.now(tz.local);
    final dates = <tz.TZDateTime>[];
    final ids = <String>{};
    for (final row in medicines) {
      final active = row['active']?.toString().toLowerCase();
      if (active == 'false' || active == '0') continue;
      final id = row['scheduleId'];
      final time = row['time'];
      if ((active != 'true' && active != '1') ||
          id is! String ||
          id.trim().isEmpty ||
          !ids.add(id) ||
          time is! String ||
          !RegExp(r'^([01]\d|2[0-3]):[0-5]\d(:00)?$').hasMatch(time)) {
        throw StateError('Invalid medication schedule.');
      }
      final hour = int.parse(time.substring(0, 2));
      final minute = int.parse(time.substring(3, 5));
      var date =
          tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      final effectiveFrom = row['effectiveFrom']?.toString();
      if (effectiveFrom != null) {
        final start = DateTime.tryParse(effectiveFrom);
        if (start == null) throw StateError('Invalid schedule start date.');
        final firstDay = tz.TZDateTime(
            tz.local, start.year, start.month, start.day, hour, minute);
        if (firstDay.isAfter(date)) date = firstDay;
      }
      if (!date.isAfter(now)) {
        date = tz.TZDateTime(
            tz.local, now.year, now.month, now.day + 1, hour, minute);
      }
      dates.add(date);
    }
    return dates..sort();
  }

  Map<int, String?> _owned(Map<int, String?> pending) => {
        for (final entry in pending.entries)
          if (entry.value == _legacy ||
              entry.value?.startsWith(_prefix) == true)
            entry.key: entry.value,
      };

  Future<void> _check(bool ask) async {
    if (!await _device.permissions(ask)) {
      _rearm = true;
      warning.value =
          'Reminders unconfirmed. Allow notifications and Alarms & reminders, then tap the bell.';
      throw StateError(warning.value!);
    }
  }

  Future<String> syncSchedules(List<Map<String, dynamic>> medications,
          {bool askPermission = false, bool refresh = false}) =>
      _run(() async {
        if (!_enabled) return '';
        try {
          await initialize();
          final dates = _validate(medications);
          await _check(askPermission);
          final pending = await _device.pending();
          final obsolete = _owned(pending);
          final desired = <int, String>{};
          final additions = <int, tz.TZDateTime>{};
          final retained = <int, tz.TZDateTime>{};
          var next = 10000;

          // Notifications are generic. Match one per occurrence, including equal
          // times, without putting patient or medication identifiers in Android.
          for (final date in dates) {
            final payload = '$_prefix${date.hour * 60 + date.minute}';
            final existing = obsolete.keys
                .where((id) => obsolete[id] == payload)
                .firstOrNull;
            if (existing != null) {
              obsolete.remove(existing);
              desired[existing] = payload;
              retained[existing] = date;
            } else {
              while (pending.containsKey(next) || _diagnostics.contains(next)) {
                next++;
              }
              desired[next] = payload;
              additions[next++] = date;
            }
          }

          final staged = <int>[];
          try {
            for (final entry in additions.entries) {
              staged.add(entry.key);
              await _device.schedule(
                  entry.key, entry.value, desired[entry.key]!);
            }
            // Android may retain cached requests after exact alarm access is revoked.
            if (_rearm || refresh) {
              for (final entry in retained.entries) {
                await _device.schedule(
                    entry.key, entry.value, desired[entry.key]!);
              }
            }
            final snapshot = await _device.pending();
            if (desired.entries.any((e) => snapshot[e.key] != e.value)) {
              throw StateError('Replacement reminders could not be verified.');
            }
            await _check(false);
          } catch (_) {
            // The plugin can fail after writing a request. Only roll back new IDs.
            for (final id in staged) {
              try {
                await _device.cancel(id);
              } catch (_) {
                // Reconcile remaining staged requests on the next sync.
              }
            }
            rethrow;
          }

          // Once cleanup starts never roll back verified replacements.
          for (final id in obsolete.keys) {
            await _device.cancel(id);
          }
          for (final id in _diagnostics.where(pending.containsKey)) {
            await _device.cancel(id);
          }
          if (!mapEquals(_owned(await _device.pending()), desired)) {
            throw StateError('Reminder update incomplete.');
          }
          _rearm = false;
          warning.value = null;
          if (dates.isEmpty) return 'No active medication reminders.';
          return '${dates.length} daily reminder(s) scheduled.\nNext reminder: ${dates.first}';
        } catch (_) {
          warning.value ??= warningText;
          rethrow;
        }
      });

  Future<void> clearReminders() {
    _enabled = false;
    _patientId = null;
    appointmentWarning.value = null;
    return _run(() async {
      await initialize();
      await _device.clear();
      warning.value = null;
    });
  }

  Future<Map<String, int>> readAppointmentReminders(String patientId) =>
      _run(() async {
        _checkPatient(patientId);
        return _readAppointmentSettings(patientId);
      });

  Future<void> saveAppointmentReminder(
          String patientId, String appointmentId, int? minutes) =>
      _run(() async {
        _checkPatient(patientId);
        if (appointmentId.trim().isEmpty ||
            (minutes != null && !appointmentIntervals.contains(minutes))) {
          throw StateError('Invalid appointment reminder setting.');
        }
        final settings = await _readAppointmentSettings(patientId);
        if (minutes == null) {
          settings.remove(appointmentId);
        } else {
          settings[appointmentId] = minutes;
        }
        await _writeAppointmentSettings(patientId, settings);
      });

  void _checkPatient(String patientId) {
    if (!_ownsPatient(patientId)) {
      throw StateError('Sign in again to manage appointment reminders.');
    }
  }

  Future<Map<String, int>> _readAppointmentSettings(String patientId) async {
    final encoded = await _appointmentStore.read(patientId,
        namespace: 'appointment-reminders');
    if (encoded == null || encoded.isEmpty) return {};
    final decoded = jsonDecode(encoded);
    if (decoded is! Map ||
        decoded['version'] != 1 ||
        decoded['owner'] != patientId ||
        decoded['reminders'] is! Map) {
      throw StateError('Saved appointment reminders could not be verified.');
    }
    final result = <String, int>{};
    for (final entry in (decoded['reminders'] as Map).entries) {
      if (entry.key is! String ||
          entry.value is! int ||
          !appointmentIntervals.contains(entry.value)) {
        throw StateError('Saved appointment reminders could not be verified.');
      }
      result[entry.key as String] = entry.value as int;
    }
    return result;
  }

  Future<void> _writeAppointmentSettings(
      String patientId, Map<String, int> settings) async {
    await _appointmentStore.write(
        patientId,
        jsonEncode({
          'version': 1,
          'owner': patientId,
          'reminders': settings,
        }),
        namespace: 'appointment-reminders');
  }

  static int _stableId(String payload) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(payload)) {
      hash = ((hash ^ byte) * 0x01000193) & 0x7fffffff;
    }
    return 1000000000 + (hash % 800000000);
  }

  static String _hash(String value) => _stableId(value).toRadixString(16);

  Future<Map<String, int>> syncAppointmentReminders(
          String patientId, List<Map<String, dynamic>> appointments,
          {bool askPermission = false}) =>
      _run(() async {
        _checkPatient(patientId);
        try {
          await initialize();
          final settings = await _readAppointmentSettings(patientId);
          final validIds = <String>{};
          final appointmentsById = <String, Map<String, dynamic>>{};
          for (final row in appointments) {
            final id = row['id'];
            final at =
                DateTime.tryParse(row['appointmentAt']?.toString() ?? '');
            final status = row['status']?.toString();
            if (id is! String ||
                id.trim().isEmpty ||
                !validIds.add(id) ||
                at == null ||
                !{'SCHEDULED', 'COMPLETED', 'CANCELLED'}.contains(status)) {
              throw StateError('Invalid appointment reminder data.');
            }
            appointmentsById[id] = row;
          }
          final removed =
              settings.keys.where((id) => !validIds.contains(id)).toList();
          for (final id in removed) {
            settings.remove(id);
          }

          final now = tz.TZDateTime.now(tz.local);
          final desired = <int, String>{};
          final dates = <int, tz.TZDateTime>{};
          var reminderTimePassed = false;
          for (final entry in settings.entries) {
            final row = appointmentsById[entry.key]!;
            if (row['status'] != 'SCHEDULED') continue;
            final parsed = DateTime.parse(row['appointmentAt'].toString());
            final appointment = tz.TZDateTime(
                tz.local,
                parsed.year,
                parsed.month,
                parsed.day,
                parsed.hour,
                parsed.minute,
                parsed.second);
            final fireAt = appointment.subtract(Duration(minutes: entry.value));
            if (!fireAt.isAfter(now)) {
              if (appointment.isAfter(now)) reminderTimePassed = true;
              continue;
            }
            final payload = '$_appointmentPrefix${_hash(patientId)}:'
                '${_hash(entry.key)}:${entry.value}:${fireAt.millisecondsSinceEpoch}';
            final id = _stableId(payload);
            if (desired.containsKey(id)) {
              throw StateError('Duplicate appointment reminder slot.');
            }
            desired[id] = payload;
            dates[id] = fireAt;
          }

          final pending = await _device.pending();
          final owned = <int, String?>{
            for (final item in pending.entries)
              if (item.value?.startsWith(_appointmentPrefix) == true)
                item.key: item.value,
          };
          final additions = desired.entries
              .where((entry) => owned[entry.key] != entry.value)
              .toList();
          final stale = owned.entries
              .where((entry) => desired[entry.key] != entry.value)
              .map((entry) => entry.key)
              .toList();

          if (desired.isNotEmpty && !await _device.permissions(askPermission)) {
            throw StateError(
                'Appointment reminders need notification and exact alarm permission.');
          }
          final staged = <int>[];
          try {
            for (final entry in additions) {
              staged.add(entry.key);
              await _device.scheduleAppointment(
                  entry.key, dates[entry.key]!, entry.value);
            }
            final snapshot = await _device.pending();
            if (desired.entries
                .any((entry) => snapshot[entry.key] != entry.value)) {
              throw StateError('Appointment reminder could not be verified.');
            }
          } catch (_) {
            for (final id in staged) {
              try {
                await _device.cancel(id);
              } catch (_) {}
            }
            rethrow;
          }
          for (final id in stale) {
            await _device.cancel(id);
          }
          if (removed.isNotEmpty) {
            await _writeAppointmentSettings(patientId, settings);
          }
          if (reminderTimePassed) {
            appointmentWarning.value =
                'The selected reminder time has already passed. No notification will be sent for that appointment.';
          } else {
            appointmentWarning.value = null;
          }
          return Map.unmodifiable(settings);
        } catch (error) {
          final message = error is StateError ? error.message.toString() : '';
          appointmentWarning.value = message
                  .toLowerCase()
                  .contains('permission')
              ? message
              : 'Appointment reminder reliability could not be confirmed. Check notification permissions and refresh appointments.';
          rethrow;
        }
      });
}
