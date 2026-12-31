import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'api.dart';

class DoseStore {
  static const _channel = MethodChannel('mediai/doses/v1');
  Future<String?> read(String owner, {String namespace = 'doses'}) =>
      _channel.invokeMethod<String>(
          'read', {'owner': owner, 'namespace': namespace});
  Future<void> write(String owner, String value, {String namespace = 'doses'}) =>
      _channel.invokeMethod<void>(
          'write', {'owner': owner, 'namespace': namespace, 'value': value});
}

enum SyncState { waiting, sending, failed, conflict }

class PendingDose {
  final String scheduleId, medicineName, date, status, operationId;
  final DateTime reportedAt;
  final SyncState state;
  const PendingDose(this.scheduleId, this.medicineName, this.date, this.status,
      this.operationId, this.reportedAt, this.state);

  PendingDose withState(SyncState next) => PendingDose(
      scheduleId, medicineName, date, status, operationId, reportedAt, next);

  Map<String, dynamic> toJson() => {
        'scheduleId': scheduleId,
        'medicineName': medicineName,
        'date': date,
        'status': status,
        'operationId': operationId,
        'reportedAt': reportedAt.toIso8601String(),
        'state': state.name,
      };

  factory PendingDose.decode(Map<String, dynamic> data) {
    final state = SyncState.values.byName(data['state']);
    if (!{'TAKEN', 'MISSED'}.contains(data['status']))
      throw const FormatException();
    return PendingDose(
        data['scheduleId'],
        data['medicineName'],
        data['date'],
        data['status'],
        data['operationId'],
        DateTime.parse(data['reportedAt']),
        state == SyncState.sending ? SyncState.failed : state);
  }
}

class OfflineService {
  static final _sessions = Expando<OfflineService>();
  final Api _api;
  final String _owner, _token;
  final DoseStore _store;
  final DateTime Function() _now;
  OfflineService._(this._api, this._owner, this._token, this._store, this._now);

  static OfflineService forSession(Api api,
      {DoseStore? store, DateTime Function()? now}) {
    final id = api.patientId;
    final token = api.token;
    if (id == null || id.isEmpty || token == null || token.isEmpty) {
      throw StateError('Sign in as a patient.');
    }
    final current = _sessions[api];
    if (current != null && current._owner == id && current._token == token)
      return current;
    final service = OfflineService._(
        api, id, token, store ?? DoseStore(), now ?? DateTime.now);
    _sessions[api] = service;
    return service;
  }

  bool get active =>
      _api.patientId == _owner &&
      _api.token == _token &&
      _sessions[_api] == this;
  void _check() {
    if (!active) throw StateError('Session expired. Sign in again.');
  }

  bool _busy = false;
  bool _ready = false;
  bool get ready => active && _ready;
  bool get syncing => _busy;
  List<PendingDose> _records = [];
  List<PendingDose> get pendingDoses =>
      active ? List.unmodifiable(_records) : const [];
  int get pendingCount => pendingDoses.length;
  bool get hasPending => pendingCount > 0;
  String? sendingId;
  String? storageError;
  static const _failure =
      'Secure storage unavailable. Changes could not be verified. Refresh to retry before reporting a dose.';

  Future<void> _exclusive(Future<void> Function() operation) async {
    _check();
    if (_busy)
      throw StateError('A confirmation is being processed. Please wait.');
    _busy = true;
    try {
      await operation();
    } finally {
      _busy = false;
    }
  }

  Future<void> restore() async {
    if (ready) return;
    await _exclusive(() async {
      try {
        final value = await _store.read(_owner);
        _check();
        final records = <PendingDose>[];
        if (value != null) {
          final data = jsonDecode(value);
          if (data['owner'] != _owner || data['version'] != 1)
            throw const FormatException();
          for (final item in data['records'] as List) {
            records.add(PendingDose.decode(item));
          }
        }
        _records = records;
        _ready = true;
        storageError = null;
      } catch (_) {
        storageError = _failure;
        throw StateError(_failure);
      }
    });
  }

  Future<void> _commit(List<PendingDose> next) async {
    _check();
    if (!ready) throw StateError(_failure);
    try {
      await _store.write(
          _owner, jsonEncode({'version': 1, 'owner': _owner, 'records': next}));
    } catch (_) {
      // A failed acknowledgement can mean either version is on disk.
      // Block further changes until a fresh read resolves that ambiguity.
      _ready = false;
      storageError = _failure;
      throw StateError(_failure);
    }
    _check();
    _records = next;
  }

  String _day(DateTime time) => time
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .split('T')
      .first;
  String get today => _day(_now());
  Map<String, dynamic>? _savedSchedule;
  DateTime? _lastSynced;
  Map<String, dynamic> _copy(Map<String, dynamic> data) =>
      jsonDecode(jsonEncode(data));
  void saveSchedule(Map<String, dynamic> data) {
    _check();
    if (data['date'] != today || data['doses'] is! List) {
      clear();
      return;
    }
    _savedSchedule = _copy(data);
    _lastSynced = _now();
  }

  Map<String, dynamic>? getSchedule() {
    final saved = _savedSchedule;
    if (!active || saved == null || saved['date'] != today) {
      clear();
      return null;
    }
    return _copy(saved);
  }

  String get lastSyncedText {
    final t = _lastSynced;
    if (t == null) return 'Not synchronized yet';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  PendingDose? pendingForSchedule(String id) => pendingDoses
      .where((d) => d.scheduleId == id && d.date == today)
      .firstOrNull;

  String label(PendingDose d) {
    if (d.date != today) return 'Previous-day review required';
    if (sendingId == d.operationId) return 'Synchronizing…';
    return switch (d.state) {
      SyncState.conflict => 'Conflict detected',
      SyncState.failed ||
      SyncState.sending =>
        'Synchronization failed. Check the server record before retrying.',
      SyncState.waiting => 'Saved offline · Waiting to synchronize',
    };
  }

  Future<void> queueDose(String scheduleId, String status,
          {DateTime? interruptedAt}) =>
      _exclusive(() async {
        final saved = _savedSchedule;
        final timestamp = (interruptedAt ?? _now()).toUtc();
        if (saved == null || saved['date'] != _day(timestamp))
          throw StateError('Refresh today’s schedule first.');
        if (!{'TAKEN', 'MISSED'}.contains(status))
          throw StateError('Invalid confirmation.');
        if (_records
            .any((d) => d.scheduleId == scheduleId && d.date == saved['date']))
          throw StateError('Already saved offline.');
        final row = (saved['doses'] as List)
            .whereType<Map>()
            .where((d) => d['scheduleId'] == scheduleId)
            .firstOrNull;
        if (row == null || !{'PENDING', 'OVERDUE'}.contains(row['status'])) {
          throw StateError('Reconnect to review this dose before changing it.');
        }
        final random = Random.secure();
        final id =
            base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
        await _commit([
          ..._records,
          PendingDose(
              scheduleId,
              row['name']?.toString() ?? 'Medicine',
              saved['date'],
              status,
              id,
              timestamp,
              interruptedAt == null ? SyncState.waiting : SyncState.failed)
        ]);
      });

  Future<void> _state(PendingDose dose, SyncState state) => _commit([
        for (final item in _records)
          if (item.operationId == dose.operationId)
            item.withState(state)
          else
            item
      ]);

  Future<void> syncDose(Api api, PendingDose dose) => _exclusive(() async {
        if (api != _api || !_records.contains(dose))
          throw StateError('Refresh before synchronizing.');
        if (dose.date != today || dose.state == SyncState.conflict)
          throw StateError('Manual review required.');
        sendingId = dose.operationId;
        try {
          await _state(dose, SyncState.sending);
          try {
            if (dose.date != today)
              throw StateError('Previous-day review required.');
            final result = await api.request(
                'PUT',
                '/doses/${Uri.encodeComponent(dose.scheduleId)}?offlineSync=true',
                {'date': dose.date, 'status': dose.status});
            if (result is! Map || result['status'] != dose.status)
              throw StateError('Server response unconfirmed.');
          } catch (e) {
            if (active)
              await _state(
                  dose,
                  e is ApiException && e.statusCode == 409
                      ? SyncState.conflict
                      : SyncState.failed);
            rethrow;
          }
          await _commit(_records
              .where((d) => d.operationId != dose.operationId)
              .toList());
        } finally {
          sendingId = null;
        }
      });

  Future<void> syncEligible() async {
    for (final dose in pendingDoses) {
      if (dose.date != today || dose.state == SyncState.conflict) continue;
      try {
        await syncDose(_api, dose);
      } on ApiException catch (e) {
        if (e.statusCode != 409) rethrow;
      }
    }
  }

  Future<void> removePending(PendingDose dose) => _exclusive(() async {
        if (!_records.contains(dose))
          throw StateError('Refresh before removing.');
        await _commit([..._records]..remove(dose));
      });

  Future<void> discardAll() => _exclusive(() => _commit([]));

  void clear() {
    _savedSchedule = null;
    _lastSynced = null;
  }

  static void clearSession(Api api) {
    final service = _sessions[api];
    service?.clear();
    service?._records = [];
    _sessions[api] = null;
  }
}
