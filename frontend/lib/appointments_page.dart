import 'package:flutter/material.dart';
import 'api.dart';
import 'notification_service.dart';

String _str(dynamic value) => value?.toString() ?? '';
String _two(int n) => n.toString().padLeft(2, '0');
String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
String _iso(DateTime d) => '${_day(d)}T${_two(d.hour)}:${_two(d.minute)}';
DateTime _now() {
  final t = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(t.year, t.month, t.day, t.hour, t.minute);
}

DateTime? _date(dynamic value) => DateTime.tryParse(_str(value));
String _status(String value) => switch (value) {
      'COMPLETED' => 'Completed',
      'CANCELLED' => 'Cancelled',
      _ => 'Scheduled',
    };

String _displayAt(BuildContext context, DateTime d) =>
    '${_day(d)} at ${TimeOfDay.fromDateTime(d).format(context)} IST';

class AppointmentsPage extends StatefulWidget {
  final Api api;
  const AppointmentsPage({super.key, required this.api});

  @override
  State<AppointmentsPage> createState() => _AppointmentsPageState();
}

class _AppointmentsPageState extends State<AppointmentsPage> {
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  bool _loaded = false;
  bool _upcoming = true;
  String? _error;
  String? _reminderError;
  Map<String, int> _reminders = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _fetch({bool askReminderPermission = false}) async {
    final data = await widget.api.request('GET', '/appointments');
    if (data is! List || data.any((e) => e is! Map)) {
      throw const FormatException('Unexpected appointment response.');
    }
    final records =
        data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (records.any(
        (r) => _date(r['appointmentAt']) == null || _str(r['id']).isEmpty)) {
      throw const FormatException('Invalid appointment record.');
    }
    if (!mounted) return;
    setState(() {
      _items = records;
      _loaded = true;
      _error = null;
    });
    final patientId = widget.api.patientId;
    if (patientId != null) {
      try {
        final saved = await NotificationService.instance
            .syncAppointmentReminders(patientId, records,
                askPermission: askReminderPermission);
        if (mounted) {
          setState(() {
            _reminders = saved;
            _reminderError =
                NotificationService.instance.appointmentWarning.value;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _reminderError =
              NotificationService.instance.appointmentWarning.value ??
                  'Appointment reminder reliability could not be confirmed.');
        }
      }
    }
  }

  Future<void> _load() async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _fetch();
    } catch (e) {
      if (mounted)
        setState(() {
          _error = userError(e);
          _loaded = false;
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save([Map<String, dynamic>? row]) async {
    if (!_loaded || _busy) return;
    // The dialog returns a validated payload but does not change the database.
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AppointmentEditor(
          record: row,
          reminderMinutes: row == null ? null : _reminders[row['id']]),
    );
    if (payload == null || !mounted || _busy) return;
    final reminderMinutes = payload.remove('reminderMinutes') as int?;
    await _mutate(
      row == null ? 'POST' : 'PUT',
      row == null ? '/appointments' : '/appointments/${row['id']}',
      payload,
      row == null ? 'Appointment saved.' : 'Appointment updated.',
      reminderMinutes: reminderMinutes,
      reminderChanged: true,
    );
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    if (_busy || !_loaded) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete appointment?'),
        content: const Text(
            'This removes the saved appointment and its follow-up information. It does not cancel a booking with the hospital.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted || _busy) return;
    await _mutate(
        'DELETE', '/appointments/${row['id']}', null, 'Appointment deleted.');
  }

  Future<void> _mutate(String method, String path, Object? body, String success,
      {int? reminderMinutes, bool reminderChanged = false}) async {
    setState(() => _busy = true);
    bool committed = false;
    try {
      final response = await widget.api.request(method, path, body);
      committed = true;
      String? reminderFailure;
      if (reminderChanged && widget.api.patientId != null) {
        final id = method == 'POST' && response is Map
            ? response['id']?.toString()
            : path.split('/').last;
        if (id == null || id.isEmpty) {
          reminderFailure =
              'The appointment was saved, but its reminder setting could not be matched.';
        } else {
          try {
            await NotificationService.instance.saveAppointmentReminder(
                widget.api.patientId!, id, reminderMinutes);
          } catch (_) {
            reminderFailure =
                'The appointment was saved, but the reminder setting could not be securely saved.';
          }
        }
      }
      await _fetch(
          askReminderPermission: reminderChanged && reminderMinutes != null);
      _message(reminderFailure ?? success);
    } catch (e) {
      if (mounted) {
        if (committed) {
          setState(() {
            _loaded = false;
            _error = 'Change saved, but refresh failed: ${userError(e)}';
          });
        } else {
          // Network errors can leave an ambiguous result. Force a refresh
          // before enabling another write, to prevent accidental duplicates.
          setState(() {
            _loaded = false;
            _error =
                'Unable to confirm change: ${userError(e)}. Refresh before trying again.';
          });
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(Map<String, dynamic> row) {
    final at = _date(row['appointmentAt'])!;
    final status = _str(row['status']);
    final past = at.isBefore(_now()) && status == 'SCHEDULED';
    final follow = _date(row['followUpDate']);
    final color = status == 'COMPLETED'
        ? const Color(0xFF137C52)
        : status == 'CANCELLED'
            ? const Color(0xFF687780)
            : past
                ? const Color(0xFFB45309)
                : Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.10),
                foregroundColor: color,
                child: const Icon(Icons.event_available_outlined),
              ),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_str(row['doctorName']),
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      )),
                  if (_str(row['clinicName']).isNotEmpty)
                    Text(_str(row['clinicName'])),
                ],
              )),
              PopupMenuButton<String>(
                enabled: !_busy && _loaded,
                onSelected: (value) {
                  if (value == 'edit') _save(row);
                  if (value == 'delete') _delete(row);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'edit', child: Text('Edit / change status')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ]),
            const SizedBox(height: 12),
            Text(_displayAt(context, at),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(past ? 'Past appointment — update status' : _status(status),
                style: TextStyle(color: color, fontWeight: FontWeight.w600)),
            if (_reminders[row['id']] case final minutes?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Reminder: ${switch (minutes) {
                    15 => '15 minutes before',
                    30 => '30 minutes before',
                    60 => '1 hour before',
                    1440 => '1 day before',
                    _ => 'Set',
                  }}',
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
              ),
            if (_str(row['visitReason']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Reason: ${row['visitReason']}'),
            ],
            if (follow != null && status != 'CANCELLED') ...[
              const SizedBox(height: 8),
              Text('Follow-up date: ${_day(follow)}'),
            ],
            if (_str(row['notes']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Notes: ${row['notes']}'),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final upcoming = _items
        .where((row) =>
            row['status'] == 'SCHEDULED' &&
            !_date(row['appointmentAt'])!.isBefore(now))
        .toList()
      ..sort((a, b) =>
          _str(a['appointmentAt']).compareTo(_str(b['appointmentAt'])));
    final rows = _upcoming ? upcoming : _items;
    final today = _day(now);
    final followUps = _items.where((r) {
      final follow = _date(r['followUpDate']);
      return r['status'] != 'CANCELLED' &&
          follow != null &&
          _day(follow).compareTo(today) >= 0;
    }).toList()
      ..sort(
          (a, b) => _str(a['followUpDate']).compareTo(_str(b['followUpDate'])));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Text('Doctor appointments',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.bold,
                fontSize: 25,
              )),
          const SizedBox(height: 6),
          const Text(
              'Keep track of visits and follow-up dates. This is a personal planner, not a hospital booking service.'),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loaded && !_busy ? () => _save() : null,
            icon: const Icon(Icons.add),
            label: const Text('Add appointment'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
            OutlinedButton(
                onPressed: _busy ? null : _load,
                child: const Text('Retry / refresh')),
          ],
          if (_reminderError != null) ...[
            const SizedBox(height: 8),
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_reminderError!),
              ),
            ),
          ],
          if (_loaded) ...[
            if (upcoming.isNotEmpty)
              Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Next appointment',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold)),
                        Text(_str(upcoming.first['doctorName']),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 20)),
                        Text(_displayAt(
                            context, _date(upcoming.first['appointmentAt'])!)),
                      ]),
                ),
              ),
            if (followUps.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Upcoming follow-ups',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        for (final r in followUps)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                                '${_str(r['followUpDate'])} — ${_str(r['doctorName'])}'),
                          ),
                      ]),
                ),
              ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Upcoming')),
                ButtonSegment(value: false, label: Text('All visits')),
              ],
              selected: {_upcoming},
              showSelectedIcon: false,
              onSelectionChanged: (values) =>
                  setState(() => _upcoming = values.first),
            ),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                    'No appointments in this list. Add a visit or switch to All visits.'),
              ),
            for (final row in rows) _card(row),
          ],
          const SizedBox(height: 8),
          const Text(
              'Optional phone reminders use the same notification and alarm permissions as medicine reminders.',
              style: TextStyle(fontSize: 13)),
        ],
      ),
    );
  }
}

class _AppointmentEditor extends StatefulWidget {
  final Map<String, dynamic>? record;
  final int? reminderMinutes;
  const _AppointmentEditor({this.record, this.reminderMinutes});

  @override
  State<_AppointmentEditor> createState() => _AppointmentEditorState();
}

class _AppointmentEditorState extends State<_AppointmentEditor> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController _doctor;
  late final TextEditingController _clinic;
  late final TextEditingController _reason;
  late final TextEditingController _notes;
  late DateTime _at;
  DateTime? _follow;
  late String _visitStatus;
  String? _error;
  int? _reminderMinutes;

  @override
  void initState() {
    super.initState();
    final row = widget.record;
    _doctor = TextEditingController(text: _str(row?['doctorName']));
    _clinic = TextEditingController(text: _str(row?['clinicName']));
    _reason = TextEditingController(text: _str(row?['visitReason']));
    _notes = TextEditingController(text: _str(row?['notes']));
    _at = _date(row?['appointmentAt']) ?? _now().add(const Duration(hours: 1));
    _follow = _date(row?['followUpDate']);
    _visitStatus =
        _str(row?['status']).isEmpty ? 'SCHEDULED' : _str(row?['status']);
    _reminderMinutes = widget.reminderMinutes;
  }

  @override
  void dispose() {
    _doctor.dispose();
    _clinic.dispose();
    _reason.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _chooseDay({bool follow = false}) async {
    final first =
        follow ? DateTime(_at.year, _at.month, _at.day) : DateTime(2000);
    final original = follow ? (_follow ?? first) : _at;
    final chosen = await showDatePicker(
      context: context,
      initialDate: original.isBefore(first) ? first : original,
      firstDate: first,
      lastDate: DateTime(2100, 12, 31),
      helpText: follow ? 'Choose follow-up date' : 'Choose appointment date',
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (follow) {
        _follow = chosen;
      } else {
        _at = DateTime(
            chosen.year, chosen.month, chosen.day, _at.hour, _at.minute);
        if (_follow != null && _day(_follow!).compareTo(_day(_at)) < 0)
          _follow = null;
      }
      _error = null;
    });
  }

  Future<void> _chooseTime() async {
    final chosen = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (chosen == null || !mounted) return;
    setState(() {
      _at = DateTime(_at.year, _at.month, _at.day, chosen.hour, chosen.minute);
      _error = null;
    });
  }

  void _submit() {
    if (!(_key.currentState?.validate() ?? false)) return;
    if (_follow != null && _day(_follow!).compareTo(_day(_at)) < 0) {
      setState(() => _error = 'Follow-up cannot be before your appointment.');
      return;
    }
    Navigator.of(context).pop(<String, dynamic>{
      'doctorName': _doctor.text.trim(),
      'clinicName': _clinic.text.trim(),
      'visitReason': _reason.text.trim(),
      'notes': _notes.text.trim(),
      'appointmentAt': _iso(_at),
      'followUpDate': _follow == null ? null : _day(_follow!),
      'status': _visitStatus,
      'reminderMinutes': _reminderMinutes,
    });
  }

  Widget _field(TextEditingController controller, String label, int limit,
      {bool required = false, int lines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        controller: controller,
        maxLength: limit,
        maxLines: lines,
        decoration: InputDecoration(
            labelText: label, border: const OutlineInputBorder()),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (required && text.isEmpty) return 'Enter doctor name.';
          if (text.length > limit) return 'Too long.';
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title:
          Text(widget.record == null ? 'Add appointment' : 'Edit appointment'),
      scrollable: true,
      content: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(_doctor, 'Doctor name *', 120, required: true),
            _field(_clinic, 'Hospital / clinic (optional)', 160),
            OutlinedButton.icon(
              onPressed: () => _chooseDay(),
              icon: const Icon(Icons.calendar_today),
              label: Text('Date: ${_day(_at)}'),
            ),
            OutlinedButton.icon(
              onPressed: _chooseTime,
              icon: const Icon(Icons.access_time),
              label: Text(
                  'Time: ${TimeOfDay.fromDateTime(_at).format(context)} IST'),
            ),
            const SizedBox(height: 8),
            _field(_reason, 'Reason for visit (optional)', 250, lines: 2),
            _field(_notes, 'Notes / questions for doctor (optional)', 1000,
                lines: 3),
            const Text('Follow-up (optional)',
                style: TextStyle(fontWeight: FontWeight.w600)),
            OutlinedButton.icon(
              onPressed: () => _chooseDay(follow: true),
              icon: const Icon(Icons.event_repeat),
              label: Text(
                  _follow == null ? 'Choose follow-up date' : _day(_follow!)),
            ),
            if (_follow != null)
              TextButton(
                  onPressed: () => setState(() => _follow = null),
                  child: const Text('Clear follow-up')),
            const SizedBox(height: 8),
            const Text('Visit status',
                style: TextStyle(fontWeight: FontWeight.w600)),
            DropdownButton<String>(
              value: _visitStatus,
              isExpanded: true,
              items: [
                for (final status in ['SCHEDULED', 'COMPLETED', 'CANCELLED'])
                  DropdownMenuItem(value: status, child: Text(_status(status))),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _visitStatus = value);
              },
            ),
            const SizedBox(height: 8),
            const Text('Remind me',
                style: TextStyle(fontWeight: FontWeight.w600)),
            DropdownButton<int>(
              value: _reminderMinutes ?? 0,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 0, child: Text('No reminder')),
                DropdownMenuItem(value: 15, child: Text('15 minutes before')),
                DropdownMenuItem(value: 30, child: Text('30 minutes before')),
                DropdownMenuItem(value: 60, child: Text('1 hour before')),
                DropdownMenuItem(value: 1440, child: Text('1 day before')),
              ],
              onChanged: (value) =>
                  setState(() => _reminderMinutes = value == 0 ? null : value),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
