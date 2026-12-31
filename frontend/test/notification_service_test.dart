import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/notification_service.dart';
import 'package:mediai/offline_service.dart' show DoseStore;
import 'package:timezone/timezone.dart' as tz;

class FakeDevice implements AndroidReminders {
  final alarms = <int, String?>{7: 'unrelated'};
  final writes = <int>[];
  final cancellations = <int>[];
  bool allowed = true;
  int? failWrite;
  int? failCancel;
  bool dropWrite = false;

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> permissions(bool ask) async => allowed;
  @override
  Future<Map<int, String?>> pending() async => Map.of(alarms);
  @override
  Future<void> clear() async => alarms.clear();
  @override
  Future<void> cancel(int id) async {
    cancellations.add(id);
    if (id == failCancel) throw StateError('cancel');
    alarms.remove(id);
  }

  @override
  Future<void> schedule(int id, tz.TZDateTime date, String payload) async {
    writes.add(id);
    if (!dropWrite) alarms[id] = payload;
    if (writes.length == failWrite) throw StateError('partial write');
  }

  @override
  Future<void> scheduleAppointment(
      int id, tz.TZDateTime date, String payload) async {
    writes.add(id);
    if (!dropWrite) alarms[id] = payload;
    if (writes.length == failWrite) throw StateError('partial write');
  }
}

class FakeStore extends DoseStore {
  final values = <String, String>{};
  bool failWrite = false;

  @override
  Future<String?> read(String owner, {String namespace = 'doses'}) async =>
      values['$namespace:$owner'];

  @override
  Future<void> write(String owner, String value,
      {String namespace = 'doses'}) async {
    if (failWrite) throw StateError('storage failure');
    values['$namespace:$owner'] = value;
  }
}

Map<String, dynamic> dose(String id, String time) =>
    {'active': true, 'scheduleId': id, 'time': time};

void main() {
  late FakeDevice device;
  late NotificationService service;
  final morning = dose('a', '08:00');
  final evening = dose('b', '18:00:00');
  setUp(() async {
    device = FakeDevice();
    service = NotificationService(device)..beginPatientSession();
    await service.syncSchedules([morning]);
    device.writes.clear();
  });

  test('automatic addition preserves existing alarms, including equal times',
      () async {
    await service.syncSchedules([evening, morning, dose('c', '08:00')]);
    expect(device.writes, [10001, 10002]);
    expect(device.cancellations, isEmpty);
    expect(device.alarms[7], 'unrelated');
    final duplicate = device.writes.singleWhere(
      (id) => device.alarms[id] == 'mediai_schedule:v2:480',
    );
    await service.syncSchedules([morning, evening]);
    expect(device.cancellations, [duplicate]);
    expect(device.alarms.values, contains('mediai_schedule:v2:1080'));
    expect(device.alarms[10000], 'mediai_schedule:v2:480');
  });

  test('rollback failure is visible and next sync reconciles orphan', () async {
    device.failWrite = 1;
    device.failCancel = 10001;
    await expectLater(service.syncSchedules([evening]), throwsStateError);
    expect(device.alarms.keys, containsAll([10000, 10001]));
    expect(service.warning.value, isNotNull);
    device.failCancel = null;
    await service.syncSchedules([morning]);
    expect(device.alarms, {7: 'unrelated', 10000: 'mediai_schedule:v2:480'});
    expect(service.warning.value, isNull);
  });

  test('invalid rows and duplicate IDs cannot erase reminders', () async {
    for (final row in [
      dose('b', '25:01'),
      dose('b', '08:00:20'),
      morning,
      {'time': '09:00'}
    ]) {
      await expectLater(
          service.syncSchedules([morning, row]), throwsStateError);
    }
    expect(device.cancellations, isEmpty);
    expect(device.writes, isEmpty);
    expect(service.warning.value, isNotNull);
  });

  test('permission loss preserves requests and recovery re-arms cached IDs',
      () async {
    device.allowed = false;
    await expectLater(service.syncSchedules([evening]), throwsStateError);
    expect(service.warning.value, contains('Alarms'));
    expect(device.cancellations, isEmpty);
    expect(device.writes, isEmpty);
    device.allowed = true;
    await service.syncSchedules([morning]);
    expect(device.writes, [10000]);
    expect(service.warning.value, isNull);
  });

  test('second write fails after taking effect, rollback preserves original',
      () async {
    final original = Map.of(device.alarms);
    device.failWrite = 2;
    await expectLater(
        service.syncSchedules([evening, dose('c', '19:00')]), throwsStateError);
    expect(device.alarms, original);
    expect(service.warning.value, isNotNull);
    await service.syncSchedules([evening]);
    expect(device.alarms, {7: 'unrelated', 10001: 'mediai_schedule:v2:1080'});
    expect(service.warning.value, isNull);
  });

  test('missing replacement keeps legacy and existing reminders', () async {
    device.alarms[10001] = 'mediai_schedule';
    final original = Map.of(device.alarms);
    device.dropWrite = true;
    await expectLater(service.syncSchedules([evening]), throwsStateError);
    expect(device.alarms, original);
    device.dropWrite = false;
    await service.syncSchedules([evening]);
    expect(device.alarms, {7: 'unrelated', 10002: 'mediai_schedule:v2:1080'});
  });

  test(
      'cleanup failure keeps verified replacement and retry removes stale alarm',
      () async {
    device.failCancel = 10000;
    await expectLater(service.syncSchedules([evening]), throwsStateError);
    expect(device.alarms.keys, containsAll([10000, 10001]));
    expect(service.warning.value, isNotNull);
    device.failCancel = null;
    await service.syncSchedules([evening]);
    expect(device.writes, [10001]);
    expect(device.alarms.keys, containsAll([7, 10001]));
    expect(device.alarms.containsKey(10000), isFalse);
    expect(service.warning.value, isNull);
  });

  test('archive last dose removes only medication reminders', () async {
    await service.syncSchedules([
      {...morning, 'active': false}
    ]);
    expect(device.alarms, {7: 'unrelated'});
  });

  test(
      'appointment reminder is restored after service restart without duplicate',
      () async {
    final store = FakeStore();
    final device = FakeDevice();
    final first = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    final appointment = {
      'id': 'visit-1',
      'appointmentAt':
          DateTime.now().add(const Duration(days: 2)).toIso8601String(),
      'status': 'SCHEDULED',
    };
    await first.saveAppointmentReminder('patient-a', 'visit-1', 30);
    await first.syncAppointmentReminders('patient-a', [appointment]);
    final alarmCount = device.alarms.length;
    final restarted = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    final restored =
        await restarted.syncAppointmentReminders('patient-a', [appointment]);
    expect(restored, {'visit-1': 30});
    expect(device.alarms.length, alarmCount);
    expect(device.writes.length, 1);
  });

  test('reminder settings and notifications are isolated by patient', () async {
    final store = FakeStore();
    final device = FakeDevice();
    final service = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    await service.saveAppointmentReminder('patient-a', 'visit-1', 15);
    await expectLater(
        service.readAppointmentReminders('patient-b'), throwsStateError);
    expect(store.values.keys, ['appointment-reminders:patient-a']);
  });

  test('editing appointment reschedules and deleting cancels its alarm',
      () async {
    final store = FakeStore();
    final device = FakeDevice();
    final service = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    final original = {
      'id': 'visit-1',
      'appointmentAt':
          DateTime.now().add(const Duration(days: 2)).toIso8601String(),
      'status': 'SCHEDULED',
    };
    await service.saveAppointmentReminder('patient-a', 'visit-1', 60);
    await service.syncAppointmentReminders('patient-a', [original]);
    final oldId = device.alarms.entries
        .singleWhere((entry) =>
            entry.value?.startsWith('mediai_appointment:v1:') == true)
        .key;
    final edited = {
      ...original,
      'appointmentAt':
          DateTime.now().add(const Duration(days: 3)).toIso8601String(),
    };
    await service.syncAppointmentReminders('patient-a', [edited]);
    final activeAppointmentIds = device.alarms.entries
        .where((entry) =>
            entry.value?.startsWith('mediai_appointment:v1:') == true)
        .map((entry) => entry.key)
        .toList();
    expect(activeAppointmentIds, hasLength(1));
    expect(activeAppointmentIds.single, isNot(oldId));
    await service.syncAppointmentReminders('patient-a', []);
    expect(device.alarms, {7: 'unrelated'});
    expect(await service.readAppointmentReminders('patient-a'), isEmpty);
  });

  test('failed secure write does not claim an appointment reminder was saved',
      () async {
    final store = FakeStore()..failWrite = true;
    final service = NotificationService(FakeDevice(), appointmentStore: store)
      ..beginPatientSession('patient-a');
    await expectLater(
        service.saveAppointmentReminder('patient-a', 'visit-1', 15),
        throwsStateError);
    expect(store.values, isEmpty);
  });

  test('duplicate appointment ids are rejected before reminder changes',
      () async {
    final store = FakeStore();
    final device = FakeDevice();
    final service = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    final appointment = {
      'id': 'visit-1',
      'appointmentAt':
          DateTime.now().add(const Duration(days: 2)).toIso8601String(),
      'status': 'SCHEDULED',
    };
    await service.saveAppointmentReminder('patient-a', 'visit-1', 15);
    await expectLater(
        service
            .syncAppointmentReminders('patient-a', [appointment, appointment]),
        throwsStateError);
    expect(device.writes, isEmpty);
  });

  test('missing notification permissions leave a visible reliability warning',
      () async {
    final store = FakeStore();
    final device = FakeDevice()..allowed = false;
    final service = NotificationService(device, appointmentStore: store)
      ..beginPatientSession('patient-a');
    final appointment = {
      'id': 'visit-1',
      'appointmentAt':
          DateTime.now().add(const Duration(days: 2)).toIso8601String(),
      'status': 'SCHEDULED',
    };
    await service.saveAppointmentReminder('patient-a', 'visit-1', 15);
    await expectLater(
        service.syncAppointmentReminders('patient-a', [appointment]),
        throwsStateError);
    expect(service.appointmentWarning.value, contains('permission'));
    expect(device.alarms, {7: 'unrelated'});
  });
}
