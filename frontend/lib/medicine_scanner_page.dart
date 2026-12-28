import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class MedicineScannerPage extends StatefulWidget {
  const MedicineScannerPage({super.key});

  @override
  State<MedicineScannerPage> createState() =>
      _MedicineScannerPageState();
}

class _MedicineScannerPageState
    extends State<MedicineScannerPage> {

  static const teal = Color(0xFF087F84);

  final picker = ImagePicker();

  final name = TextEditingController();
  final strength = TextEditingController();
  final extracted = TextEditingController();

  File? selectedImage;

  String? error;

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

    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final detectedStrengths = strengthPattern
        .allMatches(text)
        .map((match) => match.group(0)!.trim())
        .toSet()
        .toList();

    final detectedNames = <String>[];

    final sameLineCandidates = <String>[];

    for (final line in lines) {

      final cleaned = line
          .replaceAll(strengthPattern, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      if (RegExp(r'[A-Za-z]{3,}').hasMatch(cleaned)) {

        detectedNames.add(cleaned);

        if (strengthPattern.hasMatch(line)) {
          sameLineCandidates.add(line);
        }
      }
    }

    setState(() {

      names = detectedNames.toSet().toList();

      strengths = detectedStrengths;

      reviewed = false;

      if (autoFill) {

        name.clear();
        strength.clear();

        // Only suggest matching details if one clear
        // candidate has a single strength.

        final uniqueCandidates =
            sameLineCandidates.toSet().toList();

        if (uniqueCandidates.length == 1) {

          final line = uniqueCandidates.first;

          final matches =
              strengthPattern.allMatches(line).toList();

          if (matches.length == 1) {

            name.text = line
                .replaceAll(strengthPattern, '')
                .trim();

            strength.text =
                matches.first.group(0)!;
          }
        }
      }

      error = text.trim().isEmpty
          ? 'No readable text found. '
            'Try a clearer photo or enter manually.'
          : null;
    });
  }

  // ================= IMAGE SCANNING =================

  Future<void> scan(ImageSource source) async {

    if (busy) return;

    setState(() {
      busy = true;
      error = null;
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

      final input =
          InputImage.fromFilePath(image.path);

      recognizer = TextRecognizer(
        script: TextRecognitionScript.latin,
      );

      final result =
          await recognizer.processImage(input);

      if (!mounted) return;

      extracted.text = result.text.trim();

      analyzeText(autoFill: true);

    } catch (e) {

      if (mounted) {

        setState(() {
          error = 'Unable to read image: $e';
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

    if (name.text.trim().isEmpty ||
        strength.text.trim().isEmpty) {

      setState(() {
        error =
            'Enter the confirmed medicine name '
            'and strength.';
      });

      return;
    }

    final result =
        '${name.text.trim()} '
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

          const Text(
            'Medicine & Prescription Scanner',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: teal,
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

              color: const Color(0xFFEAF5F5),

              borderRadius:
                  BorderRadius.circular(20),
            ),

            clipBehavior: Clip.antiAlias,

            child: selectedImage == null

                ? const Column(

                    mainAxisAlignment:
                        MainAxisAlignment.center,

                    children: [

                      Icon(
                        Icons.document_scanner_outlined,
                        size: 75,
                        color: teal,
                      ),

                      SizedBox(height: 10),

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

            onPressed: busy
                ? null
                : () => scan(ImageSource.camera),

            icon: const Icon(Icons.camera_alt),

            label: const Text('Capture photo'),
          ),

          // ================= GALLERY =================

          OutlinedButton.icon(

            onPressed: busy
                ? null
                : () => scan(ImageSource.gallery),

            icon: const Icon(Icons.photo_library),

            label: const Text('Choose from gallery'),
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
                  reviewed = false;
                  names = [];
                  strengths = [];
                  name.clear();
                  strength.clear();
                });
              },

              decoration: const InputDecoration(

                hintText:
                    'Correct unclear text only '
                    'when you can verify it.',

                border: OutlineInputBorder(),
              ),
            ),

            OutlinedButton.icon(

              onPressed: () =>
                  analyzeText(autoFill: true),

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

              controlAffinity:
                  ListTileControlAffinity.leading,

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

              onPressed:
                  reviewed ? useDetails : null,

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