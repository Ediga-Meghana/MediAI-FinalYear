import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

class SymptomAnalysisPage extends StatefulWidget {

  final Api api;

  const SymptomAnalysisPage({
    super.key,
    required this.api,
  });

  @override
  State<SymptomAnalysisPage> createState() =>
      _SymptomAnalysisPageState();
}

class _SymptomAnalysisPageState
    extends State<SymptomAnalysisPage> {

  static const teal = Color(0xFF087F84);

  final duration = TextEditingController();

  final selected = <String>{};

  List<Map<String, dynamic>> symptoms = [];

  Map<String, dynamic>? result;

  bool busy = false;

  bool? urgent;

  String? error;

  final durationOptions = [

    'Today',
    '1–2 days',
    '3–7 days',
    'More than a week',
  ];

  @override
  void initState() {

    super.initState();
    load();
  }

  @override
  void dispose() {

    duration.dispose();

    super.dispose();
  }

  List<Map<String, dynamic>> maps(dynamic value) {

    if (value is! List) return [];

    return value
        .whereType<Map>()
        .map((item) =>
            Map<String, dynamic>.from(item))
        .toList();
  }

  List<String> strings(dynamic value) {

    if (value is! List) return [];

    return value
        .map((item) => item.toString())
        .toList();
  }

  // ================= LOAD SYMPTOMS =================

  Future<void> load() async {

    if (busy) return;

    setState(() {

      busy = true;
      error = null;
    });

    try {

      final data = await widget.api.request(
        'GET',
        '/symptoms',
      );

      if (!mounted) return;

      final records = maps(data);

      final validIds = records
          .map((item) => item['id'].toString())
          .toSet();

      setState(() {

        symptoms = records;

        selected.removeWhere(
          (id) => !validIds.contains(id),
        );

        result = null;
      });

    } catch (e) {

      if (mounted) {
        setState(() => error = e.toString());
      }

    } finally {

      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= AI ANALYSIS =================

  Future<void> analyze() async {

    if (busy) return;

    if (urgent == true) return;

    if (selected.isEmpty) {

      setState(() {
        error = 'Select at least one symptom.';
      });

      return;
    }

    if (duration.text.trim().isEmpty) {

      setState(() {
        error =
            'Enter how long you have had the symptoms.';
      });

      return;
    }

    if (urgent == null) {

      setState(() {
        error =
            'Please answer the immediate help question.';
      });

      return;
    }

    setState(() {

      busy = true;

      error = null;

      result = null;
    });

    try {

      final data = await widget.api.request(

        'POST',

        '/symptom-analysis',

        {

          'symptomIds': selected.toList(),

          'duration': duration.text.trim(),

          'urgent': urgent,
        },
      );

      if (!mounted) return;

      setState(() {

        result = Map<String, dynamic>.from(data);

      });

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

  // ================= OPEN INFORMATION SOURCE =================

  Future<void> openSource(String value) async {

    final uri = Uri.tryParse(value);

    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'www.nhs.uk') {

      return;
    }

    try {

      final opened = await launchUrl(

        uri,

        mode: LaunchMode.externalApplication,
      );

      if (!opened && mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          const SnackBar(
            content: Text('Unable to open source.'),
          ),
        );
      }

    } catch (_) {

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          const SnackBar(
            content: Text('Unable to open source.'),
          ),
        );
      }
    }
  }

  // ================= INFORMATION CARD =================

  Widget section(

    String title,

    List<Widget> children,

    IconData icon,

  ) {

    return Card(

      child: Padding(

        padding: const EdgeInsets.all(18),

        child: Column(

          crossAxisAlignment:
              CrossAxisAlignment.start,

          children: [

            Row(

              children: [

                Icon(icon, color: teal),

                const SizedBox(width: 10),

                Expanded(

                  child: Text(

                    title,

                    style: const TextStyle(

                      fontSize: 19,

                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            ...children,
          ],
        ),
      ),
    );
  }

  // ================= ANALYSIS RESULT =================

Widget analysisResult(
  Map<String, dynamic> data,
) {

  final topics = maps(
    data['educationalTopics'],
  );

  final unsupported = strings(
    data['unsupportedSymptoms'],
  );

  final medicationInfo =
      (data['medicationGuidance']?.toString() ?? '')
          .replaceAll(
            'Your saved medicines are listed for reference only; '
            'they are not new treatment recommendations.',
            '',
          )
          .replaceAll(
            'Your saved medicines are listed for reference, '
            'not as treatment recommendations for these symptoms.',
            '',
          )
          .trim();

  final combinedTopics = topics.where(
    (topic) => topic['symptom']
        .toString()
        .startsWith('Combined'),
  ).toList();

  final primaryTopics = combinedTopics.isNotEmpty
      ? combinedTopics
      : topics;

  final additionalTopics = combinedTopics.isNotEmpty
      ? topics.where(
          (topic) => !combinedTopics.contains(topic),
        ).toList()
      : <Map<String, dynamic>>[];

  Widget causeDetails(
    Map<String, dynamic> topic,
  ) {

    return Column(

      crossAxisAlignment:
          CrossAxisAlignment.start,

      children: [

        Text(

          topic['symptom'].toString(),

          style: const TextStyle(

            fontSize: 18,

            fontWeight: FontWeight.bold,

            color: teal,
          ),
        ),

        const SizedBox(height: 10),

        for (final cause in strings(
          topic['possibleCauses'],
        ))

          Padding(

            padding:
                const EdgeInsets.only(bottom: 8),

            child: Row(

              crossAxisAlignment:
                  CrossAxisAlignment.start,

              children: [

                const Icon(

                  Icons.circle,

                  size: 8,

                  color: teal,
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: Text(cause),
                ),
              ],
            ),
          ),

        TextButton.icon(

          onPressed: () => openSource(
            topic['sourceUrl'].toString(),
          ),

          icon: const Icon(
            Icons.open_in_new,
            size: 16,
          ),

          label: const Text(
            'Read more',
          ),
        ),
      ],
    );
  }

  return Column(

    crossAxisAlignment:
        CrossAxisAlignment.stretch,

    children: [

      const SizedBox(height: 22),

      const Text(

        'Your symptom analysis',

        style: TextStyle(

          fontSize: 25,

          fontWeight: FontWeight.bold,

          color: teal,
        ),
      ),

      const SizedBox(height: 12),

      // ================= SELECTED SYMPTOMS =================

      Wrap(

        spacing: 8,

        runSpacing: 8,

        children: [

          for (final symptom in strings(
            data['symptoms'],
          ))

            Chip(

              label: Text(symptom),

              backgroundColor:
                  const Color(0xFFE2F2F1),
            ),
        ],
      ),

      const SizedBox(height: 12),

      const Text(
        'Possible explanations, not a confirmed diagnosis.',
        style: TextStyle(

          color: Color(0xFFB45309),

          fontWeight: FontWeight.w600,
        ),
      ),

      // ================= POSSIBLE CAUSES =================

      if (primaryTopics.isNotEmpty)

        section(

          'Possible causes',

          [

            for (final topic in primaryTopics)
              causeDetails(topic),
          ],

          Icons.psychology_outlined,
        ),

      // ================= OPTIONAL ADDITIONAL INFORMATION =================

      if (additionalTopics.isNotEmpty)

        Card(

          child: ExpansionTile(

            title: const Text(
              'More symptom information',
            ),

            leading: const Icon(
              Icons.info_outline,
              color: teal,
            ),

            children: [

              Padding(

                padding: const EdgeInsets.all(16),

                child: Column(

                  crossAxisAlignment:
                      CrossAxisAlignment.start,

                  children: [

                    for (final topic in additionalTopics)
                      causeDetails(topic),
                  ],
                ),
              ),
            ],
          ),
        ),

      // ================= MEDICINE INFORMATION =================

      if (medicationInfo.isNotEmpty &&
          primaryTopics.isNotEmpty)

        section(

          'Medicine information',

          [

            Text(

              medicationInfo,

              style: const TextStyle(
                height: 1.5,
              ),
            ),
          ],

          Icons.medication_outlined,
        ),

      // ================= HEALTH GUIDANCE =================

      section(

        'What to do next',

        [

          Text(

            data['guidance']?.toString() ?? '',

            style: const TextStyle(
              height: 1.5,
            ),
          ),
        ],

        Icons.health_and_safety_outlined,
      ),

      if (unsupported.isNotEmpty &&
          primaryTopics.isNotEmpty)

        Padding(

          padding: const EdgeInsets.all(8),

          child: Text(

            'General cause information is not yet '
            'available for: ${unsupported.join(', ')}.',

            style: const TextStyle(
              color: Colors.grey,
              fontSize: 13,
            ),
          ),
        ),

      const SizedBox(height: 16),
    ],
  );
}

  // ================= MAIN INTERFACE =================

  @override
  Widget build(BuildContext context) {

    return Scaffold(

      appBar: AppBar(

        title: const Text('Symptom analyzer'),

        actions: [

          IconButton(

            onPressed: busy ? null : load,

            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: ListView(

        padding: const EdgeInsets.all(20),

        children: [

          const Text(

            'AI Symptom Analyzer',

            style: TextStyle(

              fontSize: 27,

              color: teal,

              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Select the symptoms from your records '
            'that belong to your current concern.',
          ),

          const SizedBox(height: 18),

          // ================= SYMPTOM SELECTION =================

          const Text(
            'Select symptoms',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),

          Text(
            '${selected.length} / 10 selected',
          ),

          const SizedBox(height: 8),

          if (!busy && symptoms.isEmpty)

            const Text(
              'Record symptoms in Symptom Tracker first.',
            ),

          for (final item in symptoms)

            Card(

              child: CheckboxListTile(

                value: selected.contains(
                  item['id'].toString(),
                ),

                title: Text(
                  item['symptomName'].toString(),
                ),

                subtitle: Text(
                  '${item['severity']} · '
                  '${item['symptomDate']}',
                ),

                onChanged: busy

                    ? null

                    : (value) {

                        final id = item['id'].toString();

                        if (value == true &&
                            selected.length >= 10) {

                          setState(() {

                            error =
                                'Select up to 10 symptoms.';
                          });

                          return;
                        }

                        setState(() {

                          if (value == true) {

                            selected.add(id);

                          } else {

                            selected.remove(id);
                          }

                          result = null;
                          error = null;
                        });
                      },
              ),
            ),

          const SizedBox(height: 20),

          // ================= DURATION =================

          const Text(

            'How long have you had these symptoms?',

            style: TextStyle(

              fontSize: 18,

              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          Wrap(

            spacing: 8,

            runSpacing: 8,

            children: [

              for (final option in durationOptions)

                ChoiceChip(

                  label: Text(option),

                  selected: duration.text == option,

                  onSelected: busy

                      ? null

                      : (_) {

                          setState(() {

                            duration.text = option;

                            result = null;
                          });
                        },
                ),
            ],
          ),

          const SizedBox(height: 10),

          TextField(

            controller: duration,

            enabled: !busy,

            maxLength: 120,

            onChanged: (_) {

              setState(() => result = null);
            },

            decoration: const InputDecoration(

              labelText: 'Duration or additional details',

              hintText: 'Example: since yesterday',
            ),
          ),

          const SizedBox(height: 18),

          // ================= IMMEDIATE HELP QUESTION =================

          const Text(

            'Do you believe you need immediate medical help?',

            style: TextStyle(

              fontSize: 17,

              fontWeight: FontWeight.bold,
            ),
          ),

          Wrap(

            spacing: 12,

            children: [

              ChoiceChip(

                label: const Text('Yes'),

                selected: urgent == true,

                onSelected: busy

                    ? null

                    : (_) {

                        setState(() {

                          urgent = true;

                          result = null;
                        });
                      },
              ),

              ChoiceChip(

                label: const Text('No'),

                selected: urgent == false,

                onSelected: busy

                    ? null

                    : (_) {

                        setState(() {

                          urgent = false;

                          result = null;
                        });
                      },
              ),
            ],
          ),

          if (urgent == true)

            Container(

              padding: const EdgeInsets.all(15),

              margin: const EdgeInsets.only(top: 12),

              decoration: BoxDecoration(

                color: const Color(0xFFFEE2E2),

                borderRadius:
                    BorderRadius.circular(12),
              ),

              child: const Text(

                'Seek immediate medical or emergency '
                'assistance. Do not wait for AI. '
                'MediAI has not contacted anyone.',

                style: TextStyle(

                  color: Color(0xFF991B1B),

                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          const SizedBox(height: 18),

          // ================= ANALYZE BUTTON =================

          FilledButton.icon(

            onPressed:
                busy || urgent != false || selected.isEmpty

                    ? null

                    : analyze,

            icon: const Icon(
              Icons.auto_awesome,
            ),

            label: Text(

              busy

                  ? 'Please wait...'

                  : 'Analyze My Symptoms',
            ),
          ),

          const SizedBox(height: 10),

          const Text(
            'Only educational information is provided. '
            'AI cannot confirm a disease or decide '
            'whether you need emergency treatment.',
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey,
            ),
          ),

          if (busy) ...[

            const SizedBox(height: 12),

            const LinearProgressIndicator(),
          ],

          if (error != null)

            Padding(

              padding: const EdgeInsets.all(12),

              child: Text(

                error!,

                style: const TextStyle(
                  color: Colors.red,
                ),
              ),
            ),

          if (result != null)

            analysisResult(result!),
        ],
      ),
    );
  }
}