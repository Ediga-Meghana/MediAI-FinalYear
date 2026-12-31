import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

class SymptomAnalysisPage extends StatefulWidget {
  final Api api;
  final ValueChanged<String>? onAskAssistant;

  const SymptomAnalysisPage({
    super.key,
    required this.api,
    this.onAskAssistant,
  });

  @override
  State<SymptomAnalysisPage> createState() => _SymptomAnalysisPageState();
}

class _SymptomAnalysisPageState extends State<SymptomAnalysisPage> {
  final duration = TextEditingController();
  String durationUnit = 'days';
  int? get durationValue => int.tryParse(duration.text.trim());

  final selected = <String>{};

  List<Map<String, dynamic>> symptoms = [];

  Map<String, dynamic>? result;

  bool busy = false;
  bool analyzing = false;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _resultKey = GlobalKey();

  bool? urgent;

  String? error;

  final durationOptions = [
    'Today',
    '1-2 days',
    '3-7 days',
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
    _scrollController.dispose();

    super.dispose();
  }

  List<Map<String, dynamic>> maps(dynamic value) {
    if (value is! List) return [];

    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  List<String> strings(dynamic value) {
    if (value is! List) return [];

    return value.map((item) => item.toString()).toList();
  }

  String assistantDraft(Map<String, dynamic> data) {
    final names = strings(data['symptoms']);
    final reportedDuration = data['duration']?.toString().trim() ?? '';
    return "I'm experiencing ${names.join(', ')}${reportedDuration.isEmpty ? '' : ' for $reportedDuration'}. What general information and warning signs should I know about?";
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

      final validIds = records.map((item) => item['id'].toString()).toSet();

      setState(() {
        symptoms = records;

        selected.removeWhere(
          (id) => !validIds.contains(id),
        );

        result = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => error = userError(e));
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

    if (duration.text.trim().isEmpty ||
        (durationValue != null &&
            (durationValue! < 1 || durationValue! > 999))) {
      setState(() {
        error =
            'Choose a duration or enter a number from 1 to 999 and select its unit.';
      });

      return;
    }

    if (urgent == null) {
      setState(() {
        error = 'Please answer the immediate help question.';
      });

      return;
    }

    setState(() {
      busy = true;
      analyzing = true;

      error = null;

      result = null;
    });

    try {
      final data = await widget.api.request(
        'POST',
        '/symptom-analysis',
        {
          'symptomIds': selected.toList(),
          if (durationValue != null) ...{
            'durationValue': durationValue,
            'durationUnit': durationUnit,
          } else
            'duration': duration.text.trim(),
          'urgent': urgent,
        },
      );

      if (!mounted) return;

      setState(() {
        result = Map<String, dynamic>.from(data);
      });
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final resultContext = _resultKey.currentContext;
      if (resultContext != null) {
        await Scrollable.ensureVisible(
          resultContext,
          alignment: 0.02,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = userError(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          analyzing = false;
        });
      }
    }
  }

  // ================= OPEN INFORMATION SOURCE =================

  Future<void> openSource(String value) async {
    final uri = Uri.tryParse(value);

    if (uri == null || uri.scheme != 'https' || uri.host != 'www.nhs.uk') {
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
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
    final immediateHelp = data['immediateHelpRequested'] == true;
    final topics = maps(
      data['educationalTopics'],
    );

    final unsupported = strings(
      data['unsupportedSymptoms'],
    );

    final medicationInfo = (data['medicationGuidance']?.toString() ?? '')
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

    final supportedTopics = topics
        .where((topic) => strings(topic['possibleCauses']).isNotEmpty)
        .toList();

    final combinedTopics = supportedTopics
        .where(
          (topic) => topic['symptom'].toString().startsWith('Combined'),
        )
        .toList();

    final primaryTopics =
        combinedTopics.isNotEmpty ? combinedTopics : supportedTopics;

    final additionalTopics = combinedTopics.isNotEmpty
        ? supportedTopics
            .where(
              (topic) => !combinedTopics.contains(topic),
            )
            .toList()
        : <Map<String, dynamic>>[];

    Widget causeDetails(
      Map<String, dynamic> topic,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            topic['symptom'].toString(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 10),
          for (final cause in strings(
            topic['possibleCauses'],
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.circle,
                    size: 8,
                    color: Theme.of(context).colorScheme.primary,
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

    if (immediateHelp) {
      final guidance = data['guidance']?.toString().trim() ?? '';
      final medicine = data['medicationGuidance']?.toString().trim() ?? '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 18),
          Text(
            'Your symptom assessment',
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.emergency_outlined,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Seek immediate help',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color:
                                Theme.of(context).colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    guidance.isEmpty
                        ? 'Seek immediate medical or emergency assistance. Do not wait for AI.'
                        : guidance,
                    style: TextStyle(
                      height: 1.5,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                  if (medicine.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      medicine,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),

        Text(
          'Your symptom assessment',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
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
                    Theme.of(context).colorScheme.secondaryContainer,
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
              for (final topic in primaryTopics) causeDetails(topic),
            ],
            Icons.psychology_outlined,
          ),

        if (primaryTopics.isEmpty)
          section(
            'Possible explanations',
            [
              Text(
                unsupported.isEmpty
                    ? 'There are no supported possible explanations available for these symptoms. MediAI will not guess at causes.'
                    : 'There are no supported possible explanations available for ${unsupported.join(', ')}. MediAI will not guess at causes.',
                style: const TextStyle(height: 1.5),
              ),
              const SizedBox(height: 8),
              const Text(
                'You can ask the AI Assistant for general educational information or discuss your symptoms with a healthcare professional.',
              ),
            ],
            Icons.info_outline,
          ),

        // ================= OPTIONAL ADDITIONAL INFORMATION =================

        if (additionalTopics.isNotEmpty)
          Card(
            child: ExpansionTile(
              title: const Text(
                'More symptom information',
              ),
              leading: Icon(
                Icons.info_outline,
                color: Theme.of(context).colorScheme.primary,
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final topic in additionalTopics) causeDetails(topic),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // ================= MEDICINE INFORMATION =================

        if (medicationInfo.isNotEmpty && primaryTopics.isNotEmpty)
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

        section(
          'Ask AI Assistant',
          [
            const Text(
              'Open a chat to ask a follow-up. Your symptoms will appear as an editable draft and will not be sent until you choose Send.',
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: widget.onAskAssistant == null
                  ? null
                  : () => widget.onAskAssistant!(assistantDraft(data)),
              icon: const Icon(Icons.forum_outlined),
              label: const Text('Open AI Assistant'),
            ),
          ],
          Icons.chat_bubble_outline,
        ),

        if (unsupported.isNotEmpty && primaryTopics.isNotEmpty)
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
        title: Text(analyzing ? 'Analyzing symptoms…' : 'Symptom analyzer'),
        bottom: analyzing
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
        actions: [
          IconButton(
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'AI Symptom Analyzer',
            style: TextStyle(
              fontSize: 27,
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Select the symptoms from your records '
            'that belong to your current concern.',
          ),

          if (analyzing)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Analyzing your selected symptoms…',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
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
                  '${item['severity']}  |  '
                  '${item['symptomDate']}',
                ),
                onChanged: busy
                    ? null
                    : (value) {
                        final id = item['id'].toString();

                        if (value == true && selected.length >= 10) {
                          setState(() {
                            error = 'Select up to 10 symptoms.';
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
              labelText: 'Duration (number or description)',
              hintText: 'Example: 3, or since yesterday',
            ),
          ),
          if (durationValue != null)
            DropdownButtonFormField<String>(
              initialValue: durationUnit,
              decoration: const InputDecoration(labelText: 'Duration unit'),
              items: [
                for (final unit in const [
                  'minutes',
                  'hours',
                  'days',
                  'weeks',
                  'months'
                ])
                  DropdownMenuItem(value: unit, child: Text(unit)),
              ],
              onChanged: busy
                  ? null
                  : (unit) => setState(() {
                        durationUnit = unit ?? 'days';
                        result = null;
                      }),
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
                borderRadius: BorderRadius.circular(12),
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
                busy || urgent != false || selected.isEmpty ? null : analyze,
            icon: const Icon(
              Icons.auto_awesome,
            ),
            label: Text(
              analyzing ? 'Analyzing symptoms…' : 'Analyze My Symptoms',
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

          if (analyzing) ...[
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
            KeyedSubtree(
              key: _resultKey,
              child: analysisResult(result!),
            ),
        ],
      ),
    );
  }
}
