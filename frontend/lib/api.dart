import 'dart:convert';
import 'dart:io';
import 'dart:async';

class ApiException implements Exception {
  final String message;

  const ApiException(this.message);

  @override
  String toString() => message;
}

class Api {
  static const base = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://127.0.0.1:8080/api',
  );

  String? token;

  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  Future<dynamic> request(
    String method,
    String path, [
    Object? body,
  ]) async {

    final timeout = path == '/assistant/chat'
        ? const Duration(seconds: 210)
        : const Duration(seconds: 20);

    try {

      final req = await _http.openUrl(
        method,
        Uri.parse('$base$path'),
      );

      req.headers.set(
        HttpHeaders.acceptHeader,
        'application/json',
      );

      if (token != null) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $token',
        );
      }

      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }

      final response =
          await req.close().timeout(timeout);

      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);

      dynamic data;

      try {
        data = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {
        data = null;
      }

      if (response.statusCode < 200 ||
          response.statusCode >= 300) {

        final message = data is Map
            ? data['message']
            : null;

        throw ApiException(
          message is String && message.isNotEmpty
              ? message
              : response.statusCode == 401
                  ? 'Sign-in expired or credentials are incorrect.'
                  : response.statusCode == 403
                      ? 'You do not have permission.'
                      : response.statusCode == 503
                          ? 'Service unavailable. Check backend and Ollama.'
                          : 'Request failed (HTTP ${response.statusCode}).',
        );
      }

      return data;

    } on SocketException {

      throw const ApiException(
        'Cannot reach the backend. '
        'Check Maven and adb reverse.',
      );

    } on HttpException {

      throw const ApiException(
        'Connection interrupted. '
        'Check backend and USB connection.',
      );

    } on TimeoutException {

      throw ApiException(
        path == '/assistant/chat'
            ? 'AI response timed out. Please try again.'
            : 'Connection timed out. '
              'Check the backend and try again.',
      );
    }
  }

  Future<Map<String, dynamic>> authenticate(
    String path,
    Map<String, dynamic> body,
  ) async {

    final data = Map<String, dynamic>.from(
      await request('POST', path, body),
    );

    token = data['token'] as String;

    return Map<String, dynamic>.from(data['user']);
  }

  void logout() {
    token = null;
  }
}