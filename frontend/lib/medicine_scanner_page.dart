import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

final _medicineStrengthPattern = RegExp(
  r'\b\d+(?:\.\d+)?\s*(?:mg|mcg|[µμ]g|ug|g|iu)\b'
  r'(?:\s*/\s*(?:\d+(?:\.\d+)?\s*)?ml\b)?',
  caseSensitive: false,
);

enum MedicineOcrResult { unreadable, unrelated, partial, extracted }

final _medicineCuePattern = RegExp(
  r'\b(?:rx|prescription|medicine|medication|drug|dosage|dose|composition|directions|tablets?|tabs?|capsules?|caps?|syrup|suspension|solution|drops?|injection|injectable|ointment|cream|gel|inhaler|patch)\b',
  caseSensitive: false,
);

bool _hasNamedStrengthLine(String text) {
  for (final line in text.split('\n')) {
    if (!_medicineStrengthPattern.hasMatch(line)) continue;
    final candidate = line
        .replaceAll(_medicineStrengthPattern, ' ')
        .replaceAll(
            RegExp(
                r'\b(?:rx|prescription|medicine|medication|drug|tablet|tablets|tab|tabs|capsule|capsules|cap|caps|syrup|oral|take|each|daily|once|twice|three|morning|night)\b',
                caseSensitive: false),
            ' ')
        .replaceAll(RegExp(r'[^A-Za-z]+'), ' ')
        .trim();
    final words = candidate
        .split(RegExp(r'\s+'))
        .where((word) => word.length >= 3)
        .toList();
    if (words.isNotEmpty && words.length <= 2) return true;
  }
  return false;
}

/// Conservatively accepts OCR text only when medicine units appear with
/// prescription or pharmaceutical-form evidence.
bool hasCredibleMedicineText(String text) {
  final hasStrength = _medicineStrengthPattern.hasMatch(text);
  final hasCue = _medicineCuePattern.hasMatch(text);
  return hasStrength && hasCue ||
      hasCue &&
          RegExp(r'\b(?:take|once|twice|daily|morning|evening)\b',
                  caseSensitive: false)
              .hasMatch(text);
}

MedicineOcrResult classifyMedicineOcrText(String text) {
  final words = RegExp(r'[A-Za-z]{2,}').allMatches(text).length;
  if (text.trim().isEmpty || words == 0) return MedicineOcrResult.unreadable;

  final hasStrength = _medicineStrengthPattern.hasMatch(text);
  final hasCue = _medicineCuePattern.hasMatch(text);
  final hasNamedStrength = _hasNamedStrengthLine(text);
  final credible = hasCredibleMedicineText(text);
  if (credible && hasStrength && hasNamedStrength) {
    return MedicineOcrResult.extracted;
  }
  if (hasStrength || hasCue || hasNamedStrength) {
    return MedicineOcrResult.partial;
  }
  return MedicineOcrResult.unrelated;
}

class MedicineScannerPage extends StatefulWidget {
  const MedicineScannerPage({super.key});

  @override
  State<MedicineScannerPage> createState() => _MedicineScannerPageState();
}

class _MedicineScannerPageState extends State<MedicineScannerPage> {
  final picker = ImagePicker();

  final name = TextEditingController();
  final strength = TextEditingController();
  final extracted = TextEditingController();

  File? selectedImage;

  String? error;
  MedicineOcrResult? scanResult;

  bool busy = false;
  bool reviewed = false;

  List<String> names = [];
  List<String> strengths = [];

  final strengthPattern = RegExp(
    r'\b\d+(?:\.\d+)?\s*(?:mg|mcg|µg|μg|g|iu)\b'
    r'(?:\s*/\s*(?:\d+(?:\.\d+)?\s*)?ml\b)?',
    caseSensitive: false,
  );

  @override
  void dispose() {
    name.dispose();
    strength.dispose();
    extracted.dispose();

    super.dispose();
  }

  // ================= EXTRACT POSSIBLE DETAILS =================

  void analyzeText({bool autoFill = false}) {
    final text = extracted.text;

    final classification = classifyMedicineOcrText(text);
    if (classification == MedicineOcrResult.unreadable ||
        classification == MedicineOcrResult.unrelated) {
      setState(() {
        scanResult = classification;
        names = [];
        strengths = [];
        name.clear();
        strength.clear();
        reviewed = false;
        error = classification == MedicineOcrResult.unreadable
            ? 'Prescription text could not be read clearly. Retake the photo or enter medicine details manually.'
            : 'No medicine detected in this image. Choose a prescription image or enter medicine details manually.';
      });
      return;
    }

    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final detectedStrengths = {
      ..._medicineStrengthPattern
          .allMatches(text)
          .map((match) => match.group(0)!.trim()),
      ...strengthPattern
          .allMatches(text)
          .map((match) => match.group(0)!.trim()),
    }.toList();

    final detectedNames = <String>[];

    for (final line in lines) {
      final cleaned = line
          .replaceAll(_medicineStrengthPattern, '')
          .replaceAll(strengthPattern, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      if (_medicineStrengthPattern.hasMatch(line) ||
          strengthPattern.hasMatch(line)) {
        final possibleName = cleaned
            .replaceAll(
                RegExp(
                    r'\b(?:tablet|tablets|tab|tabs|capsule|capsules|cap|caps|syrup|oral|take|each|daily|once|twice|three|morning|night)\b',
                    caseSensitive: false),
                ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceFirst(
                RegExp(
                    r'^(?:rx|prescription|medicine|medication|drug)\s*[:\-]\s*',
                    caseSensitive: false),
                '')
            .trim();
        if (RegExp(r'[A-Za-z]{3,}').hasMatch(possibleName) &&
            !RegExp(r'^(?:take|each|daily|once|twice|three|morning|night)$',
                    caseSensitive: false)
                .hasMatch(possibleName)) {
          detectedNames.add(possibleName);
        }
      }
    }

    detectedNames.addAll(RegExp(
      r'\b(?:medicine|medication|drug)\s*[:\-]\s*([A-Za-z][A-Za-z0-9 +()/\-]{1,79})',
      caseSensitive: false,
    ).allMatches(text).map((match) => match.group(1)!.trim()));

    setState(() {
      scanResult = classification;
      names = detectedNames.toSet().toList();

      strengths = detectedStrengths;

      reviewed = false;

      if (autoFill) {
        name.clear();
        strength.clear();

        // Prefill only when OCR found one unambiguous candidate and strength.
        if (classification == MedicineOcrResult.extracted &&
            detectedNames.toSet().length == 1 &&
            detectedStrengths.length == 1) {
          name.text = detectedNames.single;
          strength.text = detectedStrengths.single;
        }
      }

      if (classification == MedicineOcrResult.partial) {
        error =
            'Partially recognized prescription. Review the OCR text and correct only details you can verify.';
      } else if (detectedNames.isEmpty || detectedStrengths.isEmpty) {
        error =
            'Prescription text could not be read clearly. Retake the photo or enter medicine details manually.';
      } else {
        error = null;
      }
    });
  }

  // ================= IMAGE SCANNING =================

  Future<void> scan(ImageSource source) async {
    if (busy) return;

    setState(() {
      busy = true;
      error = null;
      scanResult = null;
    });

    TextRecognizer? recognizer;

    try {
      final image = await picker.pickImage(
        source: source,
        maxWidth: 3200,
        maxHeight: 3200,
        imageQuality: 100,
      );

      if (image == null || !mounted) return;

      setState(() {
        selectedImage = File(image.path);

        extracted.clear();
        name.clear();
        strength.clear();

        names = [];
        strengths = [];

        reviewed = false;
      });

      final input = InputImage.fromFilePath(image.path);

      recognizer = TextRecognizer(
        script: TextRecognitionScript.latin,
      );

      final result = await recognizer.processImage(input);

      if (!mounted) return;

      extracted.text = result.text.trim();

      analyzeText(autoFill: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          scanResult = MedicineOcrResult.unreadable;
          error =
              'Prescription text could not be read clearly. Retake the photo or enter medicine details manually.';
        });
      }
    } finally {
      if (recognizer != null) {
        try {
          await recognizer.close();
        } catch (_) {}
      }

      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= RETURN MEDICINE DETAILS =================

  void useDetails() {
    if (!reviewed || busy) return;

    if (name.text.trim().isEmpty || strength.text.trim().isEmpty) {
      setState(() {
        error = 'Enter the confirmed medicine name '
            'and strength.';
      });

      return;
    }

    final result = '${name.text.trim()} '
        '${strength.text.trim()}';

    if (result.length > 120) {
      setState(() {
        error = 'Medicine name is too long.';
      });

      return;
    }

    Navigator.pop(context, result);
  }

  // ================= USER INTERFACE =================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan medicine'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Medicine & Prescription Scanner',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Capture a clear medicine label or '
            'one medicine entry from a prescription.',
          ),

          const SizedBox(height: 18),

          // ================= IMAGE PREVIEW =================

          Container(
            height: 250,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: selectedImage == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.document_scanner_outlined,
                        size: 75,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 10),
                      Text('Capture medicine or prescription'),
                    ],
                  )
                : InteractiveViewer(
                    child: Image.file(
                      selectedImage!,
                      fit: BoxFit.contain,
                      cacheWidth: 1600,
                    ),
                  ),
          ),

          const SizedBox(height: 15),

          // ================= CAMERA =================

          FilledButton.icon(
            onPressed: busy ? null : () => scan(ImageSource.camera),
            icon: const Icon(Icons.camera_alt),
            label:
                Text(selectedImage == null ? 'Capture photo' : 'Retake photo'),
          ),

          // ================= GALLERY =================

          OutlinedButton.icon(
            onPressed: busy ? null : () => scan(ImageSource.gallery),
            icon: const Icon(Icons.photo_library),
            label: Text(selectedImage == null
                ? 'Choose from gallery'
                : 'Choose another image'),
          ),

          if (busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            const Text(
              'Reading prescription...',
              textAlign: TextAlign.center,
            ),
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

          if (scanResult == MedicineOcrResult.extracted && error == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                'Medicine text recognized. Review every detail against the original before continuing.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

          if (selectedImage != null && !busy) ...[
            const SizedBox(height: 20),

            // ================= EDITABLE OCR TEXT =================

            const Text(
              'Recognized text',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 8),

            TextField(
              controller: extracted,
              minLines: 3,
              maxLines: 8,
              onChanged: (_) {
                setState(() {
                  scanResult = null;
                  error = null;
                  reviewed = false;
                  names = [];
                  strengths = [];
                  name.clear();
                  strength.clear();
                });
              },
              decoration: const InputDecoration(
                hintText: 'Correct unclear text only '
                    'when you can verify it.',
                border: OutlineInputBorder(),
              ),
            ),

            OutlinedButton.icon(
              onPressed: () => analyzeText(autoFill: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Analyze corrected text'),
            ),

            // ================= SELECT MEDICINE NAME =================

            if (names.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Select possible medicine name',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in names)
                    ActionChip(
                      label: Text(item),
                      onPressed: () {
                        setState(() {
                          name.text = item;
                          strength.clear();
                          reviewed = false;
                        });
                      },
                    ),
                ],
              ),
            ],

            // ================= SELECT STRENGTH =================

            if (strengths.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Select matching strength',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in strengths)
                    ActionChip(
                      label: Text(item),
                      onPressed: () {
                        setState(() {
                          strength.text = item;
                          reviewed = false;
                        });
                      },
                    ),
                ],
              ),
            ],

            const SizedBox(height: 24),

            const Text(
              'Confirm one medicine',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            // ================= MEDICINE NAME =================

            TextField(
              controller: name,
              maxLength: 120,
              onChanged: (_) {
                setState(() => reviewed = false);
              },
              decoration: const InputDecoration(
                labelText: 'Medicine name',
                prefixIcon: Icon(
                  Icons.medication_outlined,
                ),
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 12),

            // ================= STRENGTH =================

            TextField(
              controller: strength,
              maxLength: 60,
              onChanged: (_) {
                setState(() => reviewed = false);
              },
              decoration: const InputDecoration(
                labelText: 'Medicine strength',
                prefixIcon: Icon(
                  Icons.science_outlined,
                ),
                border: OutlineInputBorder(),
              ),
            ),

            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              value: reviewed,
              title: const Text(
                'I verified the medicine name and '
                'strength against the original '
                'prescription or packaging.',
              ),
              onChanged: (value) {
                setState(() {
                  reviewed = value ?? false;
                });
              },
            ),

            FilledButton.icon(
              onPressed: reviewed ? useDetails : null,
              icon: const Icon(Icons.check_circle),
              label: const Text('Use medicine details'),
            ),

            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Enter manually instead'),
            ),
          ],

          const SizedBox(height: 20),

          const Text(
            'OCR may misread handwriting. Do not guess '
            'unreadable medicine names or strengths. '
            'Confirm unclear prescriptions with a doctor '
            'or pharmacist. Enter prescribed dosage and '
            'reminder times separately.',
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
