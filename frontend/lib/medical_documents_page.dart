import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'api.dart';

const _teal = Color(0xFF087F84);
const _ink = Color(0xFF163A48);
const _limit = 5 * 1024 * 1024;

const _categories = {
  'PRESCRIPTION': 'Prescription',
  'REPORT': 'Medical report',
  'MEDICINE_PHOTO': 'Medicine photo',
  'OTHER': 'Other document',
};

String _str(dynamic v) => v?.toString() ?? '';

String _size(dynamic v) {
  final n = num.tryParse(_str(v)) ?? 0;

  return n >= 1024 * 1024
      ? '${(n / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(n / 1024).toStringAsFixed(1)} KB';
}

class MedicalDocumentsPage extends StatefulWidget {
  final Api api;

  const MedicalDocumentsPage({
    super.key,
    required this.api,
  });

  @override
  State<MedicalDocumentsPage> createState() =>
      _MedicalDocumentsPageState();
}

class _MedicalDocumentsPageState
    extends State<MedicalDocumentsPage> {

  List<Map<String, dynamic>> _items = [];

  bool _busy = false;
  bool _loaded = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ================= LOAD DOCUMENTS =================

  Future<void> _fetch() async {

    final data = await widget.api.request(
      'GET',
      '/documents',
    );

    if (data is! List ||
        data.any((e) => e is! Map)) {

      throw const FormatException(
        'Unexpected document list.',
      );
    }

    final records = data.map(
      (e) => Map<String, dynamic>.from(e as Map),
    ).toList();

    if (!mounted) return;

    setState(() {
      _items = records;
      _loaded = true;
      _error = null;
    });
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

      if (mounted) {

        setState(() {
          _loaded = false;
          _error = e.toString();
        });
      }

    } finally {

      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _message(String text) {

    if (mounted) {

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    }
  }

  // ================= AUTHENTICATED FILE REQUEST =================

  Future<http.Response> _send(
    http.BaseRequest request,
  ) async {

    final token = widget.api.token;

    if (token == null || token.isEmpty) {

      throw const ApiException(
        'Please sign in again.',
      );
    }

    request.headers['Authorization'] =
        'Bearer $token';

    request.followRedirects = false;

    final client = http.Client();

    try {

      final stream = await client.send(request)
          .timeout(const Duration(seconds: 30));

      final response =
          await http.Response.fromStream(stream)
              .timeout(const Duration(seconds: 30));

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {

        if (response.statusCode == 413) {

          throw const ApiException(
            'File exceeds the upload limit.',
          );
        }

        if (response.statusCode == 401) {

          throw const ApiException(
            'Sign-in expired. Sign in again.',
          );
        }

        if (response.statusCode == 403) {

          throw const ApiException(
            'You do not have permission.',
          );
        }

        String? message;

        try {

          final decoded = jsonDecode(response.body);

          if (decoded is Map &&
              decoded['message'] is String) {

            message = decoded['message'] as String;
          }

        } catch (_) {}

        throw ApiException(
          message ??
              'Request failed '
                  '(HTTP ${response.statusCode}).',
        );
      }

      return response;

    } finally {

      client.close();
    }
  }

  // ================= UPLOAD DOCUMENT =================

  Future<void> _upload() async {

    if (_busy || !_loaded) return;

    final type = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Choose document type'),
        children: [
          for (final entry in _categories.entries)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(context, entry.key),

              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(entry.value),
              ),
            ),
        ],
      ),
    );

    if (type == null || !mounted || _busy) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    var attempted = false;

    try {

      final file = await FilePicker.pickFile(

        type: FileType.custom,

        allowedExtensions:
            type == 'MEDICINE_PHOTO'
                ? ['jpg', 'jpeg', 'png']
                : ['pdf', 'jpg', 'jpeg', 'png'],

      );

      if (file == null || !mounted) return;

      final length = await file.length();

      if (length == null ||
          length <= 0 ||
          length > _limit) {

        throw const ApiException(
          'Choose a file up to 5 MB.',
        );
      }

      if (!mounted) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(

          title: const Text('Upload this file?'),

          content: Text(
            '${file.name}\n'
            '${_size(length)}\n\n'
            'Only upload fictional test documents. '
            'The file will be stored on your '
            'MediAI backend computer.',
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
              child: const Text('Upload'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${Api.base}/documents'),
      )

        ..fields['documentType'] = type

        ..files.add(
          http.MultipartFile(
            'file',
            file.xFile.openRead(),
            length,
            filename: file.name,
          ),
        );

      attempted = true;

      await _send(request);

      await _fetch();

      _message('Document saved.');

    } catch (e) {

      if (mounted) {

        if (attempted) {

          setState(() {
            _loaded = false;
            _error =
                'Unable to confirm upload: $e. '
                'Refresh the list before retrying.';
          });

        } else {

          _message('Unable to upload: $e');
        }
      }

    } finally {

      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ================= VIEW DOCUMENT =================

  Future<void> _open(
    Map<String, dynamic> row,
  ) async {

    if (_busy || !_loaded) return;

    setState(() => _busy = true);

    try {

      final id = Uri.encodeComponent(
        _str(row['id']),
      );

      final response = await _send(
        http.Request(
          'GET',
          Uri.parse(
            '${Api.base}/documents/$id/content',
          ),
        ),
      );

      final bytes = response.bodyBytes;

      final mime = response.headers['content-type']
          ?.split(';')
          .first
          .trim();

      if (bytes.isEmpty ||
          bytes.length > _limit ||
          ![
            'application/pdf',
            'image/png',
            'image/jpeg',
          ].contains(mime)) {

        throw const ApiException(
          'Unsupported document response.',
        );
      }

      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _DocumentViewer(
            title: _str(row['name']),
            bytes: bytes,
            isPdf: mime == 'application/pdf',
          ),
        ),
      );

    } catch (e) {

      _message('Unable to open document: $e');

    } finally {

      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ================= DELETE DOCUMENT =================

  Future<void> _delete(
    Map<String, dynamic> row,
  ) async {

    if (_busy || !_loaded) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(

        title: const Text('Delete this document?'),

        content: Text(
          'Remove ${row['name']} from MediAI? '
          'The original file on your phone '
          'will not be deleted.',
        ),

        actions: [

          TextButton(
            onPressed: () =>
                Navigator.pop(context, false),
            child: const Text('Keep'),
          ),

          FilledButton(
            onPressed: () =>
                Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true ||
        !mounted ||
        _busy) return;

    setState(() => _busy = true);

    try {

      final id = Uri.encodeComponent(
        _str(row['id']),
      );

      await widget.api.request(
        'DELETE',
        '/documents/$id',
      );

      await _fetch();

      _message('Document removed.');

    } catch (e) {

      if (mounted) {

        setState(() {
          _loaded = false;
          _error =
              'Unable to confirm deletion: $e. '
              'Refresh the list.';
        });
      }

    } finally {

      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ================= DOCUMENT CARD =================

  Widget _card(Map<String, dynamic> item) {

    final pdf =
        item['mimeType'] == 'application/pdf';

    return Card(

      margin: const EdgeInsets.only(bottom: 10),

      child: Padding(

        padding: const EdgeInsets.all(14),

        child: Column(

          crossAxisAlignment:
              CrossAxisAlignment.start,

          children: [

            Row(

              crossAxisAlignment:
                  CrossAxisAlignment.start,

              children: [

                CircleAvatar(

                  backgroundColor:
                      const Color(0xFFE5F5F4),

                  child: Icon(
                    pdf
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                    color: _teal,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(

                  child: Column(

                    crossAxisAlignment:
                        CrossAxisAlignment.start,

                    children: [

                      Text(

                        _str(item['name']),

                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: _ink,
                        ),
                      ),

                      const SizedBox(height: 4),

                      Text(
                        '${_categories[item['documentType']] ?? 'Document'}'
                        ' · ${_size(item['sizeBytes'])}',
                      ),
                    ],
                  ),
                ),

                IconButton(

                  tooltip: 'Delete document',

                  onPressed: _busy
                      ? null
                      : () => _delete(item),

                  icon: const Icon(
                    Icons.delete_outline,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            OutlinedButton.icon(

              onPressed: _busy
                  ? null
                  : () => _open(item),

              icon: const Icon(
                Icons.visibility_outlined,
              ),

              label: const Text('View document'),
            ),
          ],
        ),
      ),
    );
  }

  // ================= MAIN USER INTERFACE =================

  @override
  Widget build(BuildContext context) {

    return RefreshIndicator(

      onRefresh: _load,

      child: ListView(

        physics:
            const AlwaysScrollableScrollPhysics(),

        padding: const EdgeInsets.all(20),

        children: [

          const Text(

            'Medical documents',

            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: _ink,
            ),
          ),

          const SizedBox(height: 6),

          const Text(
            'Keep prescriptions, medical reports '
            'and medicine photos together.',
          ),

          const SizedBox(height: 14),

          FilledButton.icon(

            onPressed: _busy || !_loaded
                ? null
                : _upload,

            icon: const Icon(Icons.upload_file),

            label: const Text('Upload document'),
          ),

          const SizedBox(height: 6),

          const Text(
            'PDF, JPG or PNG · Up to 5 MB per file',
            style: TextStyle(fontSize: 13),
          ),

          const SizedBox(height: 14),

          if (_busy)
            const LinearProgressIndicator(),

          if (_error != null) ...[

            Text(
              _error!,
              style: const TextStyle(
                color: Colors.red,
              ),
            ),

            OutlinedButton(
              onPressed: _busy ? null : _load,
              child: const Text('Refresh'),
            ),
          ],

          if (_loaded && _items.isEmpty)

            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No documents saved. '
                'Upload a sample PDF or photograph.',
              ),
            ),

          if (_loaded)
            for (final item in _items)
              _card(item),

          const SizedBox(height: 12),

          const Text(
            'Academic prototype: use synthetic '
            'files only. Documents are not reviewed '
            'by AI, and medicine photos cannot '
            'prove a dose was taken.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}

// ================= DOCUMENT VIEWER =================

class _DocumentViewer extends StatelessWidget {

  final String title;
  final Uint8List bytes;
  final bool isPdf;

  const _DocumentViewer({
    required this.title,
    required this.bytes,
    required this.isPdf,
  });

  @override
  Widget build(BuildContext context) {

    return Scaffold(

      appBar: AppBar(

        title: Text(
          title,
          overflow: TextOverflow.ellipsis,
        ),
      ),

      body: isPdf

          ? PdfPreview(

              build: (_) async => bytes,

              initialPageFormat:
                  PdfPageFormat.a4,

              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              allowPrinting: false,
              allowSharing: false,
            )

          : Center(

              child: InteractiveViewer(

                child: Image.memory(

                  bytes,

                  fit: BoxFit.contain,

                  cacheWidth: 1600,

                  errorBuilder:
                      (_, error, stack) =>
                          const Text(
                    'Unable to decode this image.',
                  ),
                ),
              ),
            ),
    );
  }
}