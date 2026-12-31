import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'api.dart';

String _text(dynamic value) => value?.toString().trim() ?? '';
String _value(dynamic value) =>
    _text(value).isEmpty ? 'Not recorded' : _text(value);

List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is! List || value.any((item) => item is! Map)) {
    throw const FormatException('Unexpected report response.');
  }
  return value.map((e) => Map<String, dynamic>.from(e as Map)).toList();
}

String _day(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

String _dateOf(dynamic value) {
  final t = DateTime.tryParse(_text(value));
  if (t == null) throw const FormatException('Invalid date in report.');
  // The existing health monitoring API uses IST local date/time.
  if (t.isUtc) return _day(t.add(const Duration(hours: 5, minutes: 30)));
  return _day(t);
}

String _status(dynamic value) => switch (_text(value)) {
      'TAKEN' => 'Reported taken',
      'MISSED' => 'Reported missed',
      _ => _value(value),
    };

String _measurement(Map<String, dynamic> row) {
  final (label, unit) = switch (_text(row['measurementType'])) {
    'BLOOD_PRESSURE' => ('Blood pressure', 'mmHg'),
    'BLOOD_GLUCOSE' => ('Blood glucose', 'mg/dL'),
    'HEART_RATE' => ('Heart rate', 'bpm'),
    'WEIGHT' => ('Weight', 'kg'),
    _ => (_value(row['measurementType']), ''),
  };
  final second =
      row['secondaryValue'] == null ? '' : '/${row['secondaryValue']}';
  final context =
      _text(row['measurementContext']).replaceAll('_', ' ').toLowerCase();
  return '${_value(row['measuredAt'])} | $label: ${_value(row['primaryValue'])}$second $unit'
      '${context.isEmpty ? '' : ' ($context)'}'
      '${_text(row['notes']).isEmpty ? '' : '\nNotes: ${row['notes']}'}';
}

String _daily(Map<String, dynamic> row) {
  String metric(String key, String unit) =>
      row[key] == null ? 'Not recorded' : '${row[key]} $unit';
  final activity = _text(row['activityType']);
  final notes = _text(row['notes']);
  return '${_value(row['logDate'])} | Sleep: ${metric('sleepHours', 'hours')}'
      ' | Water: ${metric('waterMl', 'mL')} | Activity: ${metric('activityMinutes', 'min')}'
      '${activity.isEmpty ? '' : '\nActivity type: $activity'}'
      '${notes.isEmpty ? '' : '\nNotes: $notes'}';
}

String _dose(Map<String, dynamic> row) =>
    '${_value(row['date'])} ${_value(row['scheduledTime'])} IST | '
    '${_value(row['medicationName'])} | ${_value(row['doseLabel'])} | ${_status(row['status'])}';

// The built-in PDF font supports English/ASCII. Do not silently lose characters
// in a medical record. Common typographic punctuation is normalized.
String _pdfText(String text) {
  final safe = text
      .replaceAll('\u2018', "'")
      .replaceAll('\u2019', "'")
      .replaceAll('\u201c', '"')
      .replaceAll('\u201d', '"')
      .replaceAll('\u2013', '-')
      .replaceAll('\u2014', '-')
      .replaceAll('\u00a0', ' ')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\t', ' ');
  if (safe.codeUnits.any((c) => c != 10 && (c < 32 || c > 126))) {
    throw const FormatException(
      'This PDF version supports English text only. One or more records contain '
      'unsupported characters. Your records are unchanged.',
    );
  }
  return safe;
}

class _Report {
  final String start;
  final String end;
  final List<Map<String, dynamic>> doses;
  final List<Map<String, dynamic>> measurements;
  final List<Map<String, dynamic>> logs;
  final int taken;
  final int missed;

  const _Report({
    required this.start,
    required this.end,
    required this.doses,
    required this.measurements,
    required this.logs,
    required this.taken,
    required this.missed,
  });

  String get percentage => taken + missed == 0
      ? 'No confirmations'
      : '${(100 * taken / (taken + missed)).toStringAsFixed(1)}%';

  static const disclaimer =
      'Patient-entered records only. Missing entries do not mean a medicine '
      'was missed. The taken percentage is based only on recorded taken/missed '
      'confirmations, not all prescribed doses. This is not a clinical assessment.';
}

class HealthReportsPage extends StatefulWidget {
  final Api api;
  final String patientName;

  const HealthReportsPage(
      {super.key, required this.api, required this.patientName});

  @override
  State<HealthReportsPage> createState() => _HealthReportsPageState();
}

class _HealthReportsPageState extends State<HealthReportsPage> {
  int _days = 7;
  bool _busy = false;
  bool _exporting = false;
  String? _error;
  _Report? _report;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([int? days]) async {
    if (!mounted || _busy || _exporting) return;
    setState(() {
      _days = days ?? _days;
      _busy = true;
      _report = null;
      _error = null;
    });
    try {
      final result = await Future.wait<dynamic>([
        widget.api.request('GET', '/history?days=$_days'),
        widget.api.request('GET', '/health-monitoring/measurements?days=90'),
        widget.api.request('GET', '/health-monitoring/daily-logs?days=90'),
      ]);

      if (result.first is! Map) {
        throw const FormatException('Unexpected medication history response.');
      }
      final history = Map<String, dynamic>.from(result.first as Map);
      final start = _dateOf(history['startDate']);
      final end = _dateOf(history['endDate']);
      if (start.compareTo(end) > 0) {
        throw const FormatException('Invalid report period.');
      }

      List<Map<String, dynamic>> period(dynamic source, String field) {
        final rows = _rows(source).where((row) {
          final date = _dateOf(row[field]);
          return date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
        }).toList();
        rows.sort((a, b) => _text(b[field]).compareTo(_text(a[field])));
        return rows;
      }

      final doses = period(history['records'], 'date');
      final report = _Report(
        start: start,
        end: end,
        doses: doses,
        measurements: period(result[1], 'measuredAt'),
        logs: period(result[2], 'logDate'),
        taken: doses.where((r) => r['status'] == 'TAKEN').length,
        missed: doses.where((r) => r['status'] == 'MISSED').length,
      );
      // Refuse a partial report if the backend summary and received rows disagree.
      if (history['taken'] != report.taken ||
          history['missed'] != report.missed) {
        throw const FormatException(
            'Medication history totals do not match. Please refresh.');
      }
      if (mounted) setState(() => _report = report);
    } catch (e) {
      if (mounted) setState(() => _error = userError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    final report = _report;
    if (report == null || _busy || _exporting) return;
    setState(() => _exporting = true);
    try {
      final doc = pw.Document();
      pw.Widget heading(String value) => pw.Padding(
            padding: const pw.EdgeInsets.only(top: 14, bottom: 7),
            child: pw.Text(value,
                style: pw.TextStyle(
                  fontSize: 15,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.teal800,
                )),
          );
      pw.Widget line(String value) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 7),
            child: pw.Text(_pdfText(value),
                style: const pw.TextStyle(fontSize: 10)),
          );

      final sections = <pw.Widget>[
        pw.Text('MediAI | Health report',
            style: pw.TextStyle(
              fontSize: 23,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal800,
            )),
        pw.SizedBox(height: 10),
        line('Patient: ${widget.patientName}'),
        line('Period: ${report.start} to ${report.end} (IST)'),
        line(_Report.disclaimer),
        heading('Medication confirmations'),
        line(
            'Taken: ${report.taken} | Missed: ${report.missed} | Reported taken: ${report.percentage}'),
        if (report.doses.isEmpty) line('No medication confirmations recorded.'),
        for (final row in report.doses) line(_dose(row)),
        heading('Health measurements (patient entered)'),
        if (report.measurements.isEmpty)
          line('No health measurements recorded.'),
        for (final row in report.measurements) line(_measurement(row)),
        heading('Daily lifestyle records'),
        if (report.logs.isEmpty) line('No daily lifestyle records saved.'),
        for (final row in report.logs) line(_daily(row)),
      ];

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 200,
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
              'Private health information | Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        ),
        build: (_) => sections,
      ));
      final bytes = await doc.save();
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Health report PDF')),
          body: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                    'Private health information. Share only with someone you trust.'),
              ),
              Expanded(
                child: PdfPreview(
                  build: (_) async => bytes,
                  initialPageFormat: PdfPageFormat.a4,
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                  canDebug: false,
                  pdfFileName: 'MediAI-report-${report.end}.pdf',
                ),
              ),
            ],
          ),
        ),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Unable to export report: ${userError(e)}'),
          duration: const Duration(seconds: 6),
        ));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _section(String title, List<Map<String, dynamic>> rows,
      String Function(Map<String, dynamic>) describe) {
    return Card(
      child: ExpansionTile(
        title: Text(title),
        subtitle: Text('${rows.length} saved record(s)'),
        children: [
          if (rows.isEmpty)
            const ListTile(title: Text('No records in this period.')),
          for (final row in rows)
            ListTile(
              title: Text(describe(row), style: const TextStyle(fontSize: 14)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final locked = _busy || _exporting;
    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Text('Health reports',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              )),
          const SizedBox(height: 6),
          const Text(
              'Review your saved medicine and health records in one place.'),
          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 7, label: Text('Last 7 days')),
              ButtonSegment(value: 30, label: Text('Last 30 days')),
            ],
            selected: {_days},
            showSelectedIcon: false,
            onSelectionChanged: locked ? null : (values) => _load(values.first),
          ),
          const SizedBox(height: 16),
          if (locked) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text('Unable to load report: $_error',
                style: const TextStyle(color: Colors.red)),
            OutlinedButton(
                onPressed: locked ? null : () => _load(),
                child: const Text('Retry')),
          ],
          if (report != null) ...[
            Text('${report.start} to ${report.end} (IST)'),
            const SizedBox(height: 10),
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Recorded medication confirmations',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                          'Taken: ${report.taken}     Missed: ${report.missed}'),
                      Text(report.percentage,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontSize: 28,
                              fontWeight: FontWeight.bold)),
                      const Text('Reported taken percentage'),
                    ]),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: locked ? null : _preview,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(
                  _exporting ? 'Preparing PDF...' : 'Preview and share PDF'),
            ),
            const SizedBox(height: 8),
            _section('Medication history', report.doses, _dose),
            _section('Health measurements', report.measurements, _measurement),
            _section('Daily lifestyle records', report.logs, _daily),
            const SizedBox(height: 12),
            Text(_Report.disclaimer,
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            const Text(
                'PDF export currently supports English text. Records are not changed by exporting.'),
          ],
        ],
      ),
    );
  }
}
