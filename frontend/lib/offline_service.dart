import 'dart:convert';
import 'api.dart';

class PendingDose {
  final String scheduleId;
  final String medicineName;
  final String date;
  final String status;

  const PendingDose({
    required this.scheduleId,
    required this.medicineName,
    required this.date,
    required this.status,
  });
}

class OfflineService {
  static final _sessions = Expando<OfflineService>();

  final String _sessionToken;

  OfflineService._(this._sessionToken);

  Map<String, dynamic>? _savedSchedule;
  DateTime? _lastSynced;

  final List<PendingDose> _pendingDoses = [];

  bool _syncing = false;

  // ================= SESSION =================

  static OfflineService forSession(Api api) {
    final token = api.token;

    if (token == null || token.isEmpty) {
      throw StateError('Please sign in first.');
    }

    final existing = _sessions[api];

    if (existing != null &&
        existing._sessionToken == token) {
      return existing;
    }

    final service = OfflineService._(token);

    _sessions[api] = service;

    return service;
  }

  // ================= CURRENT DATE =================

  String get today {
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );

    return now.toIso8601String().split('T').first;
  }

  Map<String, dynamic> _copy(
    Map<String, dynamic> data,
  ) {
    return Map<String, dynamic>.from(
      jsonDecode(jsonEncode(data)),
    );
  }

  // ================= SCHEDULE CACHE =================

  void saveSchedule(Map<String, dynamic> data) {
    if (data['date']?.toString() != today ||
        data['doses'] is! List) {
      clear();
      return;
    }

    _savedSchedule = _copy(data);
    _lastSynced = DateTime.now();
  }

  Map<String, dynamic>? getSchedule() {
    final saved = _savedSchedule;

    if (saved == null) return null;

    if (saved['date']?.toString() != today) {
      clear();
      return null;
    }

    return _copy(saved);
  }

  DateTime? get lastSynced => _lastSynced;

  String get lastSyncedText {
    final time = _lastSynced;

    if (time == null) {
      return 'Not synchronized yet';
    }

    final hour = time.hour.toString().padLeft(2, '0');

    final minute =
        time.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  // ================= PENDING RECORDS =================

  List<PendingDose> get pendingDoses =>
      List.unmodifiable(_pendingDoses);

  int get pendingCount => _pendingDoses.length;

  bool get hasPending => _pendingDoses.isNotEmpty;

  bool get syncing => _syncing;

  PendingDose? pendingForSchedule(String scheduleId) {
    for (final dose in _pendingDoses) {
      if (dose.scheduleId == scheduleId &&
          dose.date == today) {
        return dose;
      }
    }

    return null;
  }

  // ================= SAVE OFFLINE CONFIRMATION =================

  void queueDose(String scheduleId, String status) {
    if (_syncing) {
      throw StateError(
        'Please wait until synchronization finishes.',
      );
    }

    if (status != 'TAKEN' && status != 'MISSED') {
      throw StateError('Invalid confirmation.');
    }

    final saved = getSchedule();

    if (saved == null) {
      throw StateError(
        'Connect to the backend to load today’s schedule.',
      );
    }

    if (pendingForSchedule(scheduleId) != null) {
      throw StateError(
        'This medicine already has a pending confirmation.',
      );
    }

    Map<String, dynamic>? selected;

    for (final item in saved['doses'] as List) {
      if (item is Map &&
          item['scheduleId'].toString() == scheduleId) {
        selected = Map<String, dynamic>.from(item);
        break;
      }
    }

    if (selected == null) {
      throw StateError('Medication schedule not found.');
    }

    final previousStatus =
        selected['status'].toString();

    if (previousStatus != 'PENDING' &&
        previousStatus != 'OVERDUE') {
      throw StateError(
        'Reconnect before changing an existing confirmation.',
      );
    }

    _pendingDoses.add(
      PendingDose(
        scheduleId: scheduleId,
        medicineName:
            selected['name']?.toString() ?? 'Medicine',
        date: today,
        status: status,
      ),
    );
  }

  // ================= SYNCHRONIZE =================

  Future<void> syncDose(
    Api api,
    PendingDose dose,
  ) async {
    if (_syncing) {
      throw StateError(
        'Synchronization is already running.',
      );
    }

    if (api.token != _sessionToken ||
        _sessions[api] != this) {
      throw StateError(
        'Your login session has changed.',
      );
    }

    if (!_pendingDoses.contains(dose)) {
      throw StateError(
        'Pending confirmation not found.',
      );
    }

    if (dose.date != today) {
      throw StateError(
        'This confirmation is from an earlier day. '
        'It requires manual review.',
      );
    }

    _syncing = true;

    try {
      final result = await api.request(
        'PUT',
        '/doses/${Uri.encodeComponent(dose.scheduleId)}'
        '?offlineSync=true',
        {
          'date': dose.date,
          'status': dose.status,
        },
      );

      if (result is! Map ||
          result['status'] != dose.status) {
        throw StateError(
          'Unable to verify synchronization.',
        );
      }

      _pendingDoses.remove(dose);
    } finally {
      _syncing = false;
    }
  }

  // ================= REMOVE PENDING RECORD =================

  void removePending(PendingDose dose) {
    if (_syncing) {
      throw StateError(
        'Please wait until synchronization finishes.',
      );
    }

    _pendingDoses.remove(dose);
  }

  // ================= CLEAR CACHE =================

  void clear() {
    _savedSchedule = null;
    _lastSynced = null;
  }

  static void clearSession(Api api) {
    final service = _sessions[api];

    service?.clear();
    service?._pendingDoses.clear();

    _sessions[api] = null;
  }
}