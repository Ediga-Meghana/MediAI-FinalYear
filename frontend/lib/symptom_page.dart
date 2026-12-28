import 'package:flutter/material.dart';

import 'api.dart';
import 'symptom_analysis_page.dart';

const symptomTeal = Color(0xFF087F84);

DateTime symptomToday() {
  final now = DateTime.now()
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30));

  return DateTime(now.year, now.month, now.day);
}

String dateText(DateTime date) {
  return date.toIso8601String().split('T').first;
}

bool asBool(dynamic value) {
  return value == true ||
      value == 1 ||
      value == '1' ||
      value == 'true';
}

class SymptomPage extends StatefulWidget {

  final Api api;

  const SymptomPage({
    super.key,
    required this.api,
  });

  @override
  State<SymptomPage> createState() =>
      _SymptomPageState();
}

class _SymptomPageState extends State<SymptomPage> {

  List<Map<String, dynamic>> symptoms = [];

  bool busy = false;

  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  // ================= LOAD SYMPTOMS =================

  Future<void> fetch() async {

    final data = await widget.api.request(
      'GET',
      '/symptoms',
    );

    final records = (data as List)
        .map((item) =>
            Map<String, dynamic>.from(item))
        .toList();

    if (!mounted) return;

    setState(() {

      symptoms = records;

      error = null;
    });
  }

  Future<void> run(
    Future<void> Function() action,
  ) async {

    if (busy || !mounted) return;

    setState(() {

      busy = true;

      error = null;
    });

    try {

      await action();

    } catch (e) {

      if (mounted) {

        setState(() {
          error = e.toString();
        });
      }

    } finally {

      if (mounted) {

        setState(() => busy = false);
      }
    }
  }

  Future<void> load() => run(fetch);

  void message(String text) {

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(content: Text(text)),
    );
  }

  // ================= ADD OR EDIT SYMPTOM =================

  Future<void> openEditor({
    Map<String, dynamic>? item,
  }) async {

    if (busy) return;

    final result =
        await showDialog<Map<String, dynamic>>(

      context: context,

      builder: (_) => _SymptomEditor(
        item: item,
      ),
    );

    if (result == null || !mounted) return;

    await run(() async {

      if (item == null) {

        await widget.api.request(
          'POST',
          '/symptoms',
          result,
        );

      } else {

        await widget.api.request(
          'PUT',
          '/symptoms/${item['id']}',
          result,
        );
      }

      await fetch();

      message('Symptom saved successfully.');

      if (result['wantsHelp'] == true && mounted) {

        await showDialog<void>(

          context: context,

          builder: (context) => AlertDialog(

            title: const Text('Get healthcare support'),

            content: const Text(
              'Contact a qualified healthcare professional '
              'about your concern. If you believe it is '
              'an emergency, seek immediate assistance.\n\n'
              'MediAI has not contacted anyone.',
            ),

            actions: [

              TextButton(
                onPressed: () =>
                    Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    });
  }

  // ================= DELETE SYMPTOM =================

  Future<void> remove(
    Map<String, dynamic> item,
  ) async {

    if (busy) return;

    final confirmed = await showDialog<bool>(

      context: context,

      builder: (context) => AlertDialog(

        title: const Text('Delete symptom?'),

        content: Text(
          'Remove ${item['symptomName']} '
          'from your history?',
        ),

        actions: [

          TextButton(
            onPressed: () =>
                Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),

          FilledButton(
            onPressed: () =>
                Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await run(() async {

      await widget.api.request(
        'DELETE',
        '/symptoms/${item['id']}',
      );

      await fetch();

      message('Symptom removed.');
    });
  }

  // ================= OPEN AI ANALYSIS =================

  Future<void> openAnalysis() async {

    if (busy || symptoms.isEmpty) return;

    await Navigator.of(context).push(

      MaterialPageRoute<void>(

        builder: (_) => SymptomAnalysisPage(
          api: widget.api,
        ),
      ),
    );
  }

  // ================= SEVERITY COLORS =================

  Color severityColor(String severity) {

    return switch (severity) {

      'MILD' => const Color(0xFF137C52),

      'MODERATE' => const Color(0xFFB45309),

      'SEVERE' => const Color(0xFFB91C1C),

      _ => Colors.grey,
    };
  }

  // ================= HISTORY CARD =================

  Widget symptomCard(
    Map<String, dynamic> item,
  ) {

    final severity =
        item['severity'].toString();

    final color = severityColor(severity);

    final notes =
        item['notes']?.toString() ?? '';

    return Card(

      child: Padding(

        padding: const EdgeInsets.all(16),

        child: Column(

          crossAxisAlignment:
              CrossAxisAlignment.start,

          children: [

            Row(

              children: [

                CircleAvatar(

                  backgroundColor:
                      color.withValues(alpha: 0.1),

                  child: Icon(
                    Icons.monitor_heart_outlined,
                    color: color,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(

                  child: Column(

                    crossAxisAlignment:
                        CrossAxisAlignment.start,

                    children: [

                      Text(
                        item['symptomName'].toString(),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      Text(
                        item['symptomDate'].toString(),
                      ),
                    ],
                  ),
                ),

                IconButton(

                  tooltip: 'Edit symptom',

                  onPressed: busy
                      ? null
                      : () => openEditor(item: item),

                  icon: const Icon(Icons.edit_outlined),
                ),

                IconButton(

                  tooltip: 'Delete symptom',

                  onPressed: busy
                      ? null
                      : () => remove(item),

                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Container(

              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 6,
              ),

              decoration: BoxDecoration(

                color: color.withValues(alpha: 0.1),

                borderRadius:
                    BorderRadius.circular(20),
              ),

              child: Text(

                'Reported severity: $severity',

                style: TextStyle(

                  color: color,

                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

            if (notes.isNotEmpty) ...[

              const SizedBox(height: 10),

              Text(notes),
            ],

            if (asBool(item['wantsHelp'])) ...[

              const SizedBox(height: 8),

              const Text(
                'Healthcare concern recorded. '
                'No help request has been sent.',
                style: TextStyle(
                  color: Color(0xFFB45309),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ================= MAIN SCREEN =================

  @override
  Widget build(BuildContext context) {

    return RefreshIndicator(

      onRefresh: load,

      child: ListView(

        physics:
            const AlwaysScrollableScrollPhysics(),

        padding: const EdgeInsets.all(20),

        children: [

          const Text(

            'Symptom tracker',

            style: TextStyle(

              fontSize: 27,

              fontWeight: FontWeight.bold,

              color: symptomTeal,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Record your symptoms and explore '
            'possible causes with MediAI.',
          ),

          const SizedBox(height: 18),

          // ================= RECORD SYMPTOM BUTTON =================

          FilledButton.icon(

            onPressed: busy
                ? null
                : () => openEditor(),

            icon: const Icon(Icons.add),

            label: const Text('Record symptom'),
          ),

          const SizedBox(height: 10),

          // ================= AI ANALYSIS BUTTON =================

          FilledButton.icon(

            style: FilledButton.styleFrom(

              backgroundColor:
                  const Color(0xFF7C3AED),

              foregroundColor: Colors.white,
            ),

            onPressed: busy || symptoms.isEmpty
                ? null
                : openAnalysis,

            icon: const Icon(Icons.auto_awesome),

            label: const Text('Analyze My Symptoms'),
          ),

          const SizedBox(height: 20),

          if (busy)
            const LinearProgressIndicator(),

          if (error != null) ...[

            Text(
              error!,
              style: const TextStyle(
                color: Colors.red,
              ),
            ),

            OutlinedButton(

              onPressed: busy ? null : load,

              child: const Text('Refresh'),
            ),
          ],

          const Text(

            'Symptom history',

            style: TextStyle(

              fontSize: 21,

              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          if (!busy &&
              error == null &&
              symptoms.isEmpty)

            const Card(

              child: Padding(

                padding: EdgeInsets.all(25),

                child: Text(

                  'No symptoms recorded yet.',

                  textAlign: TextAlign.center,
                ),
              ),
            ),

          for (final item in symptoms)

            symptomCard(item),

          const SizedBox(height: 20),

          const Text(
            'Symptom analysis is educational and does '
            'not replace professional medical assessment. '
            'MediAI cannot diagnose diseases or '
            'prescribe medicines.',
            style: TextStyle(

              color: Colors.grey,

              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

// ================= ADD/EDIT FORM =================

class _SymptomEditor extends StatefulWidget {

  final Map<String, dynamic>? item;

  const _SymptomEditor({
    this.item,
  });

  @override
  State<_SymptomEditor> createState() =>
      _SymptomEditorState();
}

class _SymptomEditorState
    extends State<_SymptomEditor> {

  final form = GlobalKey<FormState>();

  final custom = TextEditingController();

  final notes = TextEditingController();

  final options = [

    'Headache',
    'Fever',
    'Cough',
    'Dizziness',
    'Fatigue',
    'Nausea',
    'Body pain',
    'Stomach discomfort',
    'Other',
  ];

  String? selected;

  String? severity;

  String? error;

  DateTime? date = symptomToday();

  bool wantsHelp = false;

  @override
  void initState() {

    super.initState();

    final item = widget.item;

    if (item != null) {

      final oldName =
          item['symptomName'].toString();

      if (options.contains(oldName)) {

        selected = oldName;

      } else {

        selected = 'Other';

        custom.text = oldName;
      }

      severity = item['severity']?.toString();

      notes.text = item['notes']?.toString() ?? '';

      wantsHelp = asBool(item['wantsHelp']);

      final parsed = DateTime.tryParse(
        item['symptomDate'].toString(),
      );

      date = parsed == null
          ? null
          : DateTime(
              parsed.year,
              parsed.month,
              parsed.day,
            );

      if (date != null &&
          (date!.isBefore(DateTime(1900)) ||
          date!.isAfter(symptomToday()))) {

        date = null;
      }
    }
  }

  @override
  void dispose() {

    custom.dispose();

    notes.dispose();

    super.dispose();
  }

  Future<void> pickDate() async {

    final picked = await showDatePicker(

      context: context,

      initialDate: date ?? symptomToday(),

      firstDate: DateTime(1900),

      lastDate: symptomToday(),
    );

    if (picked != null && mounted) {

      setState(() => date = picked);
    }
  }

  void save() {

    if (!form.currentState!.validate()) return;

    if (selected == null ||
        severity == null ||
        date == null) {

      setState(() {
        error = 'Select symptom, severity and date.';
      });

      return;
    }

    final symptomName = selected == 'Other'
        ? custom.text.trim()
        : selected!;

    Navigator.pop(

      context,

      <String, dynamic>{

        'symptomName': symptomName,

        'severity': severity,

        'symptomDate': dateText(date!),

        'notes': notes.text.trim(),

        'wantsHelp': wantsHelp,
      },
    );
  }

  @override
  Widget build(BuildContext context) {

    return AlertDialog(

      title: Text(
        widget.item == null
            ? 'How are you feeling?'
            : 'Edit symptom',
      ),

      content: SizedBox(

        width: double.maxFinite,

        child: SingleChildScrollView(

          child: Form(

            key: form,

            child: Column(

              crossAxisAlignment:
                  CrossAxisAlignment.start,

              children: [

                const Text(
                  'Select symptom',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 10),

                Wrap(

                  spacing: 8,

                  runSpacing: 5,

                  children: [

                    for (final option in options)

                      ChoiceChip(

                        label: Text(option),

                        selected: selected == option,

                        onSelected: (_) {

                          setState(() {
                            selected = option;
                          });
                        },
                      ),
                  ],
                ),

                if (selected == 'Other')

                  TextFormField(

                    controller: custom,

                    maxLength: 120,

                    decoration: const InputDecoration(
                      labelText: 'Enter symptom',
                    ),

                    validator: (value) =>
                        value == null ||
                                value.trim().isEmpty
                            ? 'Required'
                            : null,
                  ),

                const SizedBox(height: 16),

                const Text(
                  'Severity',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),

                Wrap(

                  spacing: 8,

                  children: [

                    for (final value in [

                      'MILD',
                      'MODERATE',
                      'SEVERE',

                    ])

                      ChoiceChip(

                        label: Text(value),

                        selected: severity == value,

                        onSelected: (_) {

                          setState(() {
                            severity = value;
                          });
                        },
                      ),
                  ],
                ),

                const SizedBox(height: 12),

                OutlinedButton.icon(

                  onPressed: pickDate,

                  icon: const Icon(Icons.calendar_today),

                  label: Text(
                    date == null
                        ? 'Choose date'
                        : dateText(date!),
                  ),
                ),

                const SizedBox(height: 12),

                TextFormField(

                  controller: notes,

                  maxLength: 1000,

                  maxLines: 3,

                  decoration: const InputDecoration(
                    labelText: 'Additional notes (optional)',
                  ),
                ),

                CheckboxListTile(

                  contentPadding: EdgeInsets.zero,

                  controlAffinity:
                      ListTileControlAffinity.leading,

                  title: const Text(
                    'I am concerned and want '
                    'healthcare support.',
                  ),

                  subtitle: const Text(
                    'This does not contact anyone.',
                  ),

                  value: wantsHelp,

                  onChanged: (value) {

                    setState(() {
                      wantsHelp = value ?? false;
                    });
                  },
                ),

                if (error != null)

                  Text(
                    error!,
                    style: const TextStyle(
                      color: Colors.red,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),

      actions: [

        TextButton(

          onPressed: () =>
              Navigator.pop(context),

          child: const Text('Cancel'),
        ),

        FilledButton(

          onPressed: save,

          child: const Text('Save symptom'),
        ),
      ],
    );
  }
}