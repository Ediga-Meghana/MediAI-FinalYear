import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/offline_service.dart';

class MemoryStore implements DoseStore {
  final data = <String, String>{};
  bool fail = false;
  Completer<void>? gate;
  @override
  Future<String?> read(String owner, {String namespace = 'doses'}) async =>
      data[namespace == 'doses' ? owner : '$namespace:$owner'];
  @override
  Future<void> write(String owner, String value,
      {String namespace = 'doses'}) async {
    if (gate != null) await gate!.future;
    if (fail) throw StateError('disk unavailable');
    data[namespace == 'doses' ? owner : '$namespace:$owner'] = value;
  }
}

class Session extends Fake implements Api {
  Session(this.patientId, this.token);
  @override
  final String? patientId;
  @override
  String? token;
  int calls = 0;
  Object? failure;
  Completer<void>? response;
  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    calls++;
    expect(method, 'PUT');
    expect(path, '/doses/d1?offlineSync=true');
    expect(body, {'date': '2026-01-15', 'status': 'TAKEN'});
    if (response != null) await response!.future;
    if (failure != null) throw failure!;
    return {'status': 'TAKEN'};
  }
}

void main() {
  late MemoryStore disk;
  late Session api;
  late OfflineService cache;
  late DateTime time;
  OfflineService open(Session session) =>
      OfflineService.forSession(session, store: disk, now: () => time);
  Future<void> save() => cache.queueDose('d1', 'TAKEN');
  Future<OfflineService> restart() async {
    OfflineService.clearSession(api);
    api = Session('a', 'new-token');
    final restored = open(api);
    await restored.restore();
    return restored;
  }

  setUp(() async {
    time = DateTime.utc(2026, 1, 15, 18, 29);
    disk = MemoryStore();
    api = Session('a', 'session-a');
    cache = open(api);
    await cache.restore();
    cache.saveSchedule({
      'date': '2026-01-15',
      'doses': [
        {'scheduleId': 'd1', 'name': 'Demo', 'status': 'PENDING'},
        {'scheduleId': 'd2', 'name': 'Demo 2', 'status': 'OVERDUE'},
      ]
    });
  });

  test('initial network timeout across midnight preserves the original tap',
      () async {
    final tap = time;
    time = time.add(const Duration(minutes: 2));
    await cache.queueDose('d1', 'MISSED', interruptedAt: tap);
    final restored = await restart();
    final report = restored.pendingDoses.single;
    expect(report.reportedAt, tap);
    expect(report.date, '2026-01-15');
    expect(restored.label(report), 'Previous-day review required');
    await restored.syncEligible();
    expect(api.calls, 0);
  });

  test('expired session cannot inspect, send or remove retained records',
      () async {
    await save();
    final saved = cache.pendingDoses.single;
    api.token = null;
    expect(cache.pendingDoses, isEmpty);
    expect(cache.getSchedule(), isNull);
    await expectLater(cache.syncDose(api, saved), throwsStateError);
    await expectLater(cache.discardAll(), throwsStateError);
    expect(api.calls, 0);
    expect(
        (await restart()).pendingDoses.single.operationId, saved.operationId);
  });

  test('fresh login restores all fields under stable patient ID', () async {
    await save();
    await cache.queueDose('d2', 'MISSED');
    final original = cache.pendingDoses;
    final restored = await restart();
    expect(restored.pendingDoses.map((d) => d.toJson()),
        original.map((d) => d.toJson()));
    expect(original.first.reportedAt, time);
    expect(original.first.date, '2026-01-15');
    expect(original.first.operationId, isNot(original.last.operationId));
    expect(original.last.status, 'MISSED');
    expect(restored.pendingDoses.first.state, SyncState.waiting);
  });

  test('another patient and caregiver cannot use the first queue', () async {
    await save();
    final other = Session('b', 'session-b');
    final b = open(other);
    await b.restore();
    expect(b.hasPending, isFalse);
    expect(() => open(Session(null, 'caregiver')), throwsStateError);
    await expectLater(
        cache.syncDose(other, cache.pendingDoses.single), throwsStateError);
    await expectLater(
        b.syncDose(other, cache.pendingDoses.single), throwsStateError);
    expect(other.calls, 0);
    expect(api.calls, 0);
    disk.data['b'] = disk.data['a']!;
    OfflineService.clearSession(other);
    await expectLater(open(other).restore(), throwsStateError);
  });

  test('save waits for durable acknowledgement and rejects concurrent edits',
      () async {
    disk.gate = Completer();
    final writing = save();
    expect(cache.hasPending, isFalse);
    await expectLater(save(), throwsStateError);
    disk.gate!.complete();
    await writing;
    expect(cache.pendingCount, 1);
    await expectLater(save(), throwsStateError);
  });

  test('failed writes cannot publish a save or overwrite unreadable data',
      () async {
    disk.fail = true;
    await expectLater(save(), throwsStateError);
    expect(cache.hasPending, isFalse);
    expect(cache.ready, isFalse);
    expect(cache.storageError, isNotNull);
    disk.data['a'] = 'corrupt';
    disk.fail = false;
    await expectLater(cache.restore(), throwsStateError);
    await expectLater(save(), throwsStateError);
    expect(disk.data['a'], 'corrupt');
  });

  test(
      'network failure survives restart and successful retry clears only after acknowledgement',
      () async {
    await save();
    final original = cache.pendingDoses.single;
    api.failure = const ApiException('offline', connectionFailure: true);
    await expectLater(
        cache.syncDose(api, original), throwsA(isA<ApiException>()));
    final restored = await restart();
    final dose = restored.pendingDoses.single;
    expect(dose.state, SyncState.failed);
    expect(dose.operationId, original.operationId);
    await restored.syncDose(api, dose);
    await expectLater(restored.syncDose(api, dose), throwsStateError);
    expect(api.calls, 1);
    expect((await restart()).hasPending, isFalse);
  });

  test('lost local acknowledgement after server success is safe to retry',
      () async {
    await save();
    final dose = cache.pendingDoses.single;
    api.response = Completer();
    final sending = cache.syncDose(api, dose);
    await Future<void>.delayed(Duration.zero);
    expect(api.calls, 1);
    disk.fail = true;
    api.response!.complete();
    await expectLater(sending, throwsStateError);
    disk.fail = false;
    final restored = await restart();
    expect(restored.pendingDoses.single.operationId, dose.operationId);
    expect(restored.pendingDoses.single.state, SyncState.failed);
    await restored.syncEligible();
    expect(restored.hasPending, isFalse);
  });

  test('conflicting server status requires explicit review even after logout',
      () async {
    await save();
    api.failure = const ApiException('conflict', statusCode: 409);
    await cache.syncEligible();
    final restored = await restart();
    expect(restored.pendingDoses.single.state, SyncState.conflict);
    await restored.syncEligible();
    expect(api.calls, 0);
    expect(restored.hasPending, isTrue);
  });

  test('IST midnight preserves previous date and prevents transmission',
      () async {
    await save();
    time = time.add(const Duration(minutes: 1));
    final restored = await restart();
    final dose = restored.pendingDoses.single;
    expect(restored.today, '2026-01-16');
    expect(dose.date, '2026-01-15');
    expect(restored.label(dose), 'Previous-day review required');
    await expectLater(restored.syncDose(api, dose), throwsStateError);
    await restored.syncEligible();
    expect(api.calls, 0);
    expect(restored.hasPending, isTrue);
  });

  test('logout detaches in-flight sync and next login recovers it', () async {
    await save();
    api.response = Completer();
    final dose = cache.pendingDoses.single;
    final operation = cache.syncDose(api, dose);
    await Future<void>.delayed(Duration.zero);
    expect(cache.label(dose), 'Synchronizing…');
    expect(api.calls, 1);
    api.token = null;
    OfflineService.clearSession(api);
    expect(cache.pendingDoses, isEmpty);
    api.response!.complete();
    await expectLater(operation, throwsStateError);
    final restored = await restart();
    expect(restored.pendingDoses.single.state, SyncState.failed);
  });

  test('explicit discard is durable and failed discard retains reports',
      () async {
    await save();
    disk.fail = true;
    await expectLater(cache.discardAll(), throwsStateError);
    disk.fail = false;
    final restored = await restart();
    expect(restored.hasPending, isTrue);
    await restored.discardAll();
    expect((await restart()).hasPending, isFalse);
  });
}
