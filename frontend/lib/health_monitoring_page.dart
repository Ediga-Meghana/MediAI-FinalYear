import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'api.dart';

const _types = <String, (String, String, IconData)>{
  'BLOOD_PRESSURE': ('Blood pressure', 'mmHg', Icons.monitor_heart_outlined),
  'BLOOD_GLUCOSE': ('Blood glucose', 'mg/dL', Icons.water_drop_outlined),
  'HEART_RATE': ('Heart rate', 'bpm', Icons.favorite_border),
  'WEIGHT': ('Weight', 'kg', Icons.monitor_weight_outlined),
};

const _contexts = {
  '': 'Not specified',
  'FASTING': 'Fasting',
  'BEFORE_MEAL': 'Before meal',
  'AFTER_MEAL': 'After meal',
  'RANDOM': 'Random',
  'BEDTIME': 'Bedtime',
};

DateTime _istNow() {
  final t = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
}

DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

String _pad(int n) => n.toString().padLeft(2, '0');
String _date(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${_pad(t.month)}-${_pad(t.day)}';
String _time(DateTime t) => '${_pad(t.hour)}:${_pad(t.minute)}';
String _shortDate(DateTime t) => '${_pad(t.day)}/${_pad(t.month)}';
String _localIso(DateTime t) => '${_date(t)}T${_time(t)}:00';
DateTime? _parse(dynamic value) => DateTime.tryParse(value?.toString() ?? '');
String _text(dynamic value) => value?.toString() ?? '';
String? _optional(String value) => value.trim().isEmpty ? null : value.trim();

String _number(dynamic value) {
  if (value == null) return '—';
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }
  return value.toString();
}

List<Map<String, dynamic>> _rows(dynamic data) {
  if (data is! List) throw const FormatException('Unexpected server response.');
  return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
}

InputDecoration _decoration(String label, {String? suffix, String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      border: const OutlineInputBorder(),
    );

class HealthMonitoringPage extends StatefulWidget {
  final Api api;
  const HealthMonitoringPage({super.key, required this.api});

  @override
  State<HealthMonitoringPage> createState() => _HealthMonitoringPageState();
}

class _HealthMonitoringPageState extends State<HealthMonitoringPage> {
  bool busy = false;
  bool loaded = false;
  String? error;
  int days = 30;
  String tab = 'measurements';
  String type = 'BLOOD_PRESSURE';
  String dailyTrend = 'sleepHours';
  List<Map<String, dynamic>> measurements = [];
  List<Map<String, dynamic>> logs = [];

  static const dailyMetrics = <String, (String, String)>{
    'sleepHours': ('Sleep', 'hours'),
    'waterMl': ('Water intake', 'mL'),
    'activityMinutes': ('Physical activity', 'min'),
  };

  DateTime get firstDate =>
      _dateOnly(_istNow()).subtract(Duration(days: days - 1));

  @override
  void initState() {
    super.initState();
    load();
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> fetch() async {
    final result = await Future.wait<dynamic>([
      widget.api.request('GET', '/health-monitoring/measurements?days=90'),
      widget.api.request('GET', '/health-monitoring/daily-logs?days=90'),
    ]);
    final newMeasurements = _rows(result[0]);
    final newLogs = _rows(result[1]);
    // The server returns newest first. Sort explicitly for predictable display.
    newMeasurements.sort(
        (a, b) => _text(b['measuredAt']).compareTo(_text(a['measuredAt'])));
    newLogs.sort((a, b) => _text(b['logDate']).compareTo(_text(a['logDate'])));
    if (!mounted) return;
    setState(() {
      measurements = newMeasurements;
      logs = newLogs;
      loaded = true;
      error = null;
    });
  }

  Future<void> load() async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fetch();
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> mutate(
    String method,
    String path, {
    Object? body,
    required String success,
  }) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request(method, path, body);
      message(success);
      try {
        await fetch();
      } catch (e) {
        if (mounted) {
          setState(() =>
              error = 'Change saved, but refresh failed: ${userError(e)}');
        }
      }
    } catch (e) {
      message('Unable to complete request: ${userError(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool inPeriod(dynamic value) {
    final t = _parse(value);
    return t != null &&
        !_dateOnly(t).isBefore(firstDate) &&
        !_dateOnly(t).isAfter(_dateOnly(_istNow()));
  }

  List<Map<String, dynamic>> get visibleMeasurements => measurements
      .where((m) => m['measurementType'] == type && inPeriod(m['measuredAt']))
      .toList();

  List<Map<String, dynamic>> get visibleLogs =>
      logs.where((l) => inPeriod(l['logDate'])).toList();

  Future<void> editMeasurement([Map<String, dynamic>? record]) async {
    if (busy || !loaded || error != null) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _MeasurementEditor(
        initialType: type,
        firstDate: firstDate,
        record: record,
      ),
    );
    if (result == null || !mounted) return;
    setState(() => type = result['measurementType'] as String);
    await mutate(
      record == null ? 'POST' : 'PUT',
      record == null
          ? '/health-monitoring/measurements'
          : '/health-monitoring/measurements/${record['id']}',
      body: result,
      success: 'Health measurement saved.',
    );
  }

  Future<void> editLog([Map<String, dynamic>? record]) async {
    if (busy || !loaded || error != null) return;
    DateTime? day;
    if (record != null) {
      day = _parse(record['logDate']);
    } else {
      day = await showDatePicker(
        context: context,
        initialDate: _dateOnly(_istNow()),
        firstDate: firstDate,
        lastDate: _dateOnly(_istNow()),
        helpText: 'Choose daily log date (IST)',
      );
    }
    if (day == null || !mounted) return;
    final dateKey = _date(day);
    // Prefill existing data when opening the same date again.
    var existing = record;
    if (existing == null) {
      for (final item in logs) {
        if (_text(item['logDate']) == dateKey) {
          existing = item;
          break;
        }
      }
    }
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _DailyLogEditor(date: dateKey, record: existing),
    );
    if (result == null || !mounted) return;
    await mutate(
      'PUT',
      '/health-monitoring/daily-logs/$dateKey',
      body: result,
      success: 'Daily health log saved.',
    );
  }

  Future<void> confirmDelete(String path, String label) async {
    if (busy || error != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete $label?'),
        content: Text('This record will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await mutate('DELETE', path, success: 'Record deleted.');
  }

  Widget panel(Widget child) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 12),
        color: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Padding(padding: const EdgeInsets.all(15), child: child),
      );

  Widget dateFilters() => Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final period in [7, 30, 90])
            ChoiceChip(
              label: Text('$period days'),
              selected: days == period,
              onSelected: busy ? null : (_) => setState(() => days = period),
            ),
        ],
      );

  List<_BarReading> measurementBars(List<Map<String, dynamic>> records) {
    return records.take(7).toList().reversed.map((record) {
      final t = _parse(record['measuredAt']);
      return _BarReading(
        label: t == null ? '' : '${_shortDate(t)} ${_time(t)}',
        value: (record['primaryValue'] as num).toDouble(),
        second: (record['secondaryValue'] as num?)?.toDouble(),
      );
    }).toList();
  }

  List<_BarReading> dailyBars(List<Map<String, dynamic>> records) {
    return records
        .where((record) => record[dailyTrend] is num)
        .take(7)
        .toList()
        .reversed
        .map((record) {
      final t = _parse(record['logDate']);
      return _BarReading(
        label: t == null ? '' : _shortDate(t),
        value: (record[dailyTrend] as num).toDouble(),
      );
    }).toList();
  }

  Widget measurementCard(Map<String, dynamic> record) {
    final meta = _types[record['measurementType']]!;
    final t = _parse(record['measuredAt']);
    final reading = '${_number(record['primaryValue'])}'
        '${record['secondaryValue'] == null ? '' : '/${_number(record['secondaryValue'])}'}';
    final contextual = _contexts[_text(record['measurementContext'])] ?? '';
    return panel(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(meta.$3, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 9),
            Expanded(
                child: Text(meta.$1,
                    style: TextStyle(fontWeight: FontWeight.w600))),
            PopupMenuButton<String>(
              enabled: !busy && error == null,
              onSelected: (action) {
                if (action == 'edit') {
                  editMeasurement(record);
                } else {
                  confirmDelete(
                      '/health-monitoring/measurements/${record['id']}',
                      'measurement');
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        Text('$reading ${meta.$2}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 25,
              fontWeight: FontWeight.bold,
            )),
        const SizedBox(height: 4),
        if (t != null) Text('${_date(t)} · ${_time(t)} IST'),
        if (record['measurementContext'] != null && contextual.isNotEmpty)
          Text(contextual),
        if (_text(record['notes']).isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(_text(record['notes']))),
      ],
    ));
  }

  Widget metric(String label, dynamic value, String unit) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(value == null ? 'Not recorded' : '${_number(value)} $unit',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );

  Widget dailyCard(Map<String, dynamic> record) => panel(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_note_outlined,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 9),
              Expanded(
                  child: Text(_text(record['logDate']),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        color: Theme.of(context).colorScheme.onSurface,
                      ))),
              PopupMenuButton<String>(
                enabled: !busy && error == null,
                onSelected: (action) {
                  if (action == 'edit') {
                    editLog(record);
                  } else {
                    confirmDelete(
                        '/health-monitoring/daily-logs/${record['logDate']}',
                        'daily log');
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          metric('Sleep', record['sleepHours'], 'hours'),
          metric('Water', record['waterMl'], 'mL'),
          metric('Activity', record['activityMinutes'], 'min'),
          if (_text(record['activityType']).isNotEmpty)
            Text('Activity: ${record['activityType']}'),
          if (_text(record['notes']).isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(_text(record['notes']))),
        ],
      ));

  @override
  Widget build(BuildContext context) {
    final records = visibleMeasurements;
    final daily = visibleLogs;
    final canEdit = loaded && !busy && error == null;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Text('Health Monitoring',
              style: TextStyle(
                fontSize: 26,
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              )),
          const SizedBox(height: 6),
          Text(
              'Track your manually recorded health readings and daily habits.'),
          const SizedBox(height: 16),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            panel(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
                TextButton.icon(
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                  label: Text('Retry'),
                ),
              ],
            )),
          if (loaded) ...[
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('Measurements'),
                  selected: tab == 'measurements',
                  onSelected: (_) => setState(() => tab = 'measurements'),
                ),
                ChoiceChip(
                  label: Text('Daily lifestyle'),
                  selected: tab == 'daily',
                  onSelected: (_) => setState(() => tab = 'daily'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (tab == 'measurements') ...[
              DropdownButtonFormField<String>(
                key: ValueKey(type),
                initialValue: type,
                isExpanded: true,
                decoration: _decoration('Measurement type'),
                items: [
                  for (final item in _types.entries)
                    DropdownMenuItem(
                        value: item.key, child: Text(item.value.$1)),
                ],
                onChanged: busy
                    ? null
                    : (value) {
                        if (value != null) setState(() => type = value);
                      },
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: canEdit ? () => editMeasurement() : null,
                icon: const Icon(Icons.add),
                label: Text('Add health reading'),
              ),
              const SizedBox(height: 12),
              dateFilters(),
              const SizedBox(height: 12),
              if (records.isNotEmpty)
                panel(_TrendChart(
                  title: '${_types[type]!.$1} trend',
                  unit: _types[type]!.$2,
                  readings: measurementBars(records),
                  pressure: type == 'BLOOD_PRESSURE',
                )),
              const SizedBox(height: 8),
              Text('Measurement history (${records.length})',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface)),
              const SizedBox(height: 10),
              if (records.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                      'No measurements in the selected period. Add your first reading.'),
                ),
              for (final record in records) measurementCard(record),
            ] else ...[
              FilledButton.icon(
                onPressed: canEdit ? () => editLog() : null,
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text('Add or update daily log'),
              ),
              const SizedBox(height: 12),
              dateFilters(),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(dailyTrend),
                initialValue: dailyTrend,
                isExpanded: true,
                decoration: _decoration('Trend'),
                items: [
                  for (final item in dailyMetrics.entries)
                    DropdownMenuItem(
                        value: item.key, child: Text(item.value.$1)),
                ],
                onChanged: busy
                    ? null
                    : (value) {
                        if (value != null) setState(() => dailyTrend = value);
                      },
              ),
              const SizedBox(height: 12),
              if (dailyBars(daily).isNotEmpty)
                panel(_TrendChart(
                  title: '${dailyMetrics[dailyTrend]!.$1} trend',
                  unit: dailyMetrics[dailyTrend]!.$2,
                  readings: dailyBars(daily),
                )),
              Text('Daily log history (${daily.length})',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  )),
              const SizedBox(height: 10),
              if (daily.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'No daily logs in the selected period.',
                    )),
              for (final record in daily) dailyCard(record),
            ],
            const SizedBox(height: 16),
            Text(
              'Recorded values are user-reported and are not medical diagnoses. '
              'Use fictional information for prototype testing.',
              style: TextStyle(fontSize: 12, color: Color(0xFF526B73)),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _BarReading {
  const _BarReading({required this.label, required this.value, this.second});
  final String label;
  final double value;
  final double? second;
}

// A proportional horizontal bar chart using recorded values only.
class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.title,
    required this.unit,
    required this.readings,
    this.pressure = false,
  });
  final String title;
  final String unit;
  final List<_BarReading> readings;
  final bool pressure;

  Widget bar(BuildContext context, double value, double maximum, Color color) =>
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 10,
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: (value / maximum).clamp(0.0, 1.0).toDouble(),
            heightFactor: 1,
            child: ColoredBox(color: color),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    double maximum = 1;
    for (final reading in readings) {
      maximum = math
          .max(maximum, math.max(reading.value, reading.second ?? 0.0))
          .toDouble();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface)),
        const SizedBox(height: 4),
        Text('Latest ${readings.length} recorded values · $unit'),
        if (pressure)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Teal: systolic · Blue: diastolic',
                style: TextStyle(fontSize: 12)),
          ),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('0', style: TextStyle(fontSize: 11)),
          Text('${_number(maximum)} $unit', style: TextStyle(fontSize: 11)),
        ]),
        for (final reading in readings)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child:
                          Text(reading.label, style: TextStyle(fontSize: 12))),
                  Text(
                    '${_number(reading.value)}'
                    '${reading.second == null ? '' : '/${_number(reading.second)}'}',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ]),
                const SizedBox(height: 4),
                bar(context, reading.value, maximum,
                    Theme.of(context).colorScheme.primary),
                if (reading.second != null) ...[
                  const SizedBox(height: 4),
                  bar(context, reading.second!, maximum,
                      Theme.of(context).colorScheme.secondary),
                ],
              ],
            ),
          ),
        Text('Chart scale uses recorded values, not clinical target ranges.',
            style: TextStyle(fontSize: 11, color: Color(0xFF526B73))),
      ],
    );
  }
}

class _MeasurementEditor extends StatefulWidget {
  const _MeasurementEditor({
    required this.initialType,
    required this.firstDate,
    this.record,
  });
  final String initialType;
  final DateTime firstDate;
  final Map<String, dynamic>? record;

  @override
  State<_MeasurementEditor> createState() => _MeasurementEditorState();
}

class _MeasurementEditorState extends State<_MeasurementEditor> {
  final form = GlobalKey<FormState>();
  final primary = TextEditingController();
  final secondary = TextEditingController();
  final notes = TextEditingController();
  late String type;
  late DateTime measuredAt;
  String glucoseContext = '';

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    type = record?['measurementType']?.toString() ?? widget.initialType;
    primary.text = _text(record?['primaryValue']);
    secondary.text = _text(record?['secondaryValue']);
    notes.text = _text(record?['notes']);
    glucoseContext = _text(record?['measurementContext']);
    if (!_contexts.containsKey(glucoseContext)) glucoseContext = '';
    measuredAt = _parse(record?['measuredAt']) ?? _istNow();
  }

  @override
  void dispose() {
    primary.dispose();
    secondary.dispose();
    notes.dispose();
    super.dispose();
  }

  String? positiveDecimal(String? value) {
    final v = value?.trim() ?? '';
    final parsed = double.tryParse(v);
    if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(v) ||
        parsed == null ||
        !parsed.isFinite ||
        parsed <= 0) {
      return 'Enter a positive number (up to 2 decimal places).';
    }
    return null;
  }

  Future<void> pickDate() async {
    final today = _dateOnly(_istNow());
    final current = _dateOnly(measuredAt);
    final selected = await showDatePicker(
      context: context,
      initialDate: current.isAfter(today) ? today : current,
      firstDate: widget.firstDate,
      lastDate: today,
      helpText: 'Measurement date (IST)',
    );
    if (selected == null || !mounted) return;
    setState(() => measuredAt = DateTime(
          selected.year,
          selected.month,
          selected.day,
          measuredAt.hour,
          measuredAt.minute,
        ));
  }

  Future<void> pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: measuredAt.hour, minute: measuredAt.minute),
    );
    if (selected == null || !mounted) return;
    setState(() => measuredAt = DateTime(
          measuredAt.year,
          measuredAt.month,
          measuredAt.day,
          selected.hour,
          selected.minute,
        ));
  }

  void submit() {
    if (form.currentState?.validate() != true) return;
    if (measuredAt.isAfter(_istNow().add(const Duration(minutes: 1)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Measurement time cannot be in the future.')),
      );
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'measurementType': type,
      'primaryValue': double.parse(primary.text.trim()),
      'secondaryValue':
          type == 'BLOOD_PRESSURE' ? double.parse(secondary.text.trim()) : null,
      'measurementContext':
          type == 'BLOOD_GLUCOSE' ? _optional(glucoseContext) : null,
      'measuredAt': _localIso(measuredAt),
      'notes': _optional(notes.text),
    });
  }

  @override
  Widget build(BuildContext context) {
    final pressure = type == 'BLOOD_PRESSURE';
    final meta = _types[type]!;
    return AlertDialog(
      scrollable: true,
      title: Text(
          widget.record == null ? 'Add health reading' : 'Edit health reading'),
      content: SizedBox(
        width: 340,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: type,
                isExpanded: true,
                decoration: _decoration('Measurement'),
                items: [
                  for (final item in _types.entries)
                    DropdownMenuItem(
                        value: item.key, child: Text(item.value.$1)),
                ],
                onChanged: (value) {
                  if (value == null || value == type) return;
                  setState(() {
                    type = value;
                    primary.clear();
                    secondary.clear();
                    glucoseContext = '';
                  });
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: primary,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: _decoration(pressure ? 'Systolic (upper)' : meta.$1,
                    suffix: meta.$2),
                validator: positiveDecimal,
              ),
              if (pressure) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: secondary,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: _decoration('Diastolic (lower)', suffix: meta.$2),
                  validator: positiveDecimal,
                ),
              ],
              if (type == 'BLOOD_GLUCOSE') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: glucoseContext,
                  isExpanded: true,
                  decoration: _decoration('Measurement context'),
                  items: [
                    for (final item in _contexts.entries)
                      DropdownMenuItem(
                          value: item.key, child: Text(item.value)),
                  ],
                  onChanged: (value) =>
                      setState(() => glucoseContext = value ?? ''),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(_date(measuredAt)),
              ),
              OutlinedButton.icon(
                onPressed: pickTime,
                icon: const Icon(Icons.schedule),
                label: Text('${_time(measuredAt)} IST'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: notes,
                maxLines: 3,
                maxLength: 1000,
                decoration: _decoration('Notes (optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text('Cancel')),
        FilledButton(onPressed: submit, child: Text('Save reading')),
      ],
    );
  }
}

class _DailyLogEditor extends StatefulWidget {
  const _DailyLogEditor({required this.date, this.record});
  final String date;
  final Map<String, dynamic>? record;

  @override
  State<_DailyLogEditor> createState() => _DailyLogEditorState();
}

class _DailyLogEditorState extends State<_DailyLogEditor> {
  final form = GlobalKey<FormState>();
  final sleep = TextEditingController();
  final water = TextEditingController();
  final activity = TextEditingController();
  final activityType = TextEditingController();
  final notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    sleep.text = _text(record?['sleepHours']);
    water.text = _text(record?['waterMl']);
    activity.text = _text(record?['activityMinutes']);
    activityType.text = _text(record?['activityType']);
    notes.text = _text(record?['notes']);
  }

  @override
  void dispose() {
    sleep.dispose();
    water.dispose();
    activity.dispose();
    activityType.dispose();
    notes.dispose();
    super.dispose();
  }

  String? validateSleep(String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return null;
    final parsed = double.tryParse(value);
    if (!RegExp(r'^\d{1,2}(\.\d)?$').hasMatch(value) ||
        parsed == null ||
        !parsed.isFinite ||
        parsed < 0 ||
        parsed > 24) {
      return 'Enter 0–24 hours, with up to one decimal.';
    }
    return null;
  }

  String? validateInteger(String? input, int max) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return null;
    final parsed = int.tryParse(value);
    if (!RegExp(r'^\d+$').hasMatch(value) ||
        parsed == null ||
        parsed < 0 ||
        parsed > max) {
      return 'Enter a whole number from 0 to $max.';
    }
    return null;
  }

  void submit() {
    if (form.currentState?.validate() != true) return;
    final payload = <String, dynamic>{
      'sleepHours': double.tryParse(sleep.text.trim()),
      'waterMl': int.tryParse(water.text.trim()),
      'activityMinutes': int.tryParse(activity.text.trim()),
      'activityType': _optional(activityType.text),
      'notes': _optional(notes.text),
    };
    if (payload.values.every((value) => value == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Enter at least one daily health detail.')),
      );
      return;
    }
    Navigator.pop(context, payload);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.record == null
          ? 'Add daily health log'
          : 'Edit daily health log'),
      content: SizedBox(
        width: 340,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.date, style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                  'All fields are optional. Enter your actual recorded values.'),
              const SizedBox(height: 12),
              TextFormField(
                controller: sleep,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: _decoration('Sleep duration', suffix: 'hours'),
                validator: validateSleep,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: water,
                keyboardType: TextInputType.number,
                decoration: _decoration('Water consumed', suffix: 'mL'),
                validator: (v) => validateInteger(v, 2147483647),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: activity,
                keyboardType: TextInputType.number,
                decoration: _decoration('Activity duration', suffix: 'min'),
                validator: (v) => validateInteger(v, 1440),
              ),
              const SizedBox(height: 12),
              Text('Activity type (optional)'),
              const SizedBox(height: 6),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: activityType,
                builder: (_, value, child) => Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final option in [
                      'Walking',
                      'Yoga',
                      'Cycling',
                      'Exercise',
                      'Other'
                    ])
                      ChoiceChip(
                        label: Text(option),
                        selected: value.text == option,
                        onSelected: (selected) =>
                            activityType.text = selected ? option : '',
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: activityType,
                maxLength: 100,
                decoration: _decoration('Activity or custom answer'),
              ),
              TextFormField(
                controller: notes,
                maxLength: 1000,
                maxLines: 3,
                decoration: _decoration('Notes (optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text('Cancel')),
        FilledButton(onPressed: submit, child: Text('Save log')),
      ],
    );
  }
}
