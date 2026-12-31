import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode;

// Only explicitly constructed UI messages may cross the error boundary.
String userError(Object? error) {
  if (error is ApiException) return error.message;
  return 'Unable to complete this action. Refresh and try again.';
}

String requestError(int status, String path, {String? retryAfter}) {
  final delay = int.tryParse(retryAfter ?? '');
  return switch (status) {
    503 when path == '/assistant/chat' =>
      'Ollama or llama3.2:3b is unavailable on the backend computer. Check the local service and model, then retry.',
    502 when path == '/assistant/chat' =>
      'The local model did not return a usable answer. Try rephrasing or retry.',
    504 when path == '/assistant/chat' =>
      'The local model took too long to respond. It may be loading or under CPU load. Please retry.',
    400 when path.startsWith('/documents') =>
      'Check the document type, file name and size.',
    400 => 'Check the fields and their formats, then try again.',
    401 => 'Sign-in expired or credentials are incorrect.',
    403 => 'You do not have permission.',
    404 when path == '/caregiver/claim' =>
      'Invitation invalid, expired or already used.',
    404 => 'This item is unavailable. Refresh to check its status.',
    409 when path.startsWith('/doses/') =>
      'Conflict detected. Review the saved dose before changing it.',
    409 when path == '/auth/register' =>
      'Unable to register. Try signing in instead.',
    409 => 'This change conflicts with an existing record. Refresh and review.',
    413 => 'File exceeds the upload limit.',
    429 when delay != null && delay > 0 && delay <= 3600 =>
      'Too many requests. Try again in $delay seconds.',
    429 => 'Too many requests. Please wait a minute before retrying.',
    503 when path.startsWith('/documents') =>
      'Secure document storage is unavailable. Contact the administrator.',
    503 => 'Service temporarily unavailable. Try again later.',
    _ => 'Request failed (HTTP $status). Please retry.',
  };
}

class ApiException implements Exception {
  final String message;

  final int? statusCode;
  final bool connectionFailure;
  const ApiException(this.message,
      {this.statusCode, this.connectionFailure = false});

  @override
  String toString() => message;
}

class Api {
  static const _configuredBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: kDebugMode ? 'http://127.0.0.1:8080/api' : '',
  );

  static final base = validateBase(_configuredBase);

  static String validateBase(String value, {bool debug = kDebugMode}) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !(uri.isScheme('https') || (debug && uri.isScheme('http'))) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.authority.endsWith(':') ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.hasQuery ||
        uri.hasFragment ||
        RegExp(r'[\s\\]').hasMatch(value) ||
        !RegExp(r'^[a-zA-Z0-9.:-]+$').hasMatch(uri.host)) {
      throw ApiException(debug
          ? 'Set API_BASE to a valid HTTP or HTTPS backend URL.'
          : 'MediAI requires a valid HTTPS backend URL. Check API_BASE.');
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static String get unavailable => kDebugMode
      ? 'Cannot reach MediAI. Check the backend and API_BASE. '
          'For USB development, check adb reverse tcp:8080 tcp:8080.'
      : 'Cannot reach MediAI. Check your connection and try again later.';

  String? _token;
  String? _patientId;
  String? get token => _token;
  String? get patientId => _patientId;
  void Function()? onExpired;
  Timer? _expiry;

  void expire() {
    if (_token == null) return;
    logout();
    onExpired?.call();
  }

  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  HttpClient? _chatClient;

  Future<void> cancelChat(String id) async {
    _chatClient?.close(force: true);
    _chatClient = null;
    if (token != null) {
      try {
        await request('DELETE', '/assistant/chat/$id');
      } catch (_) {
        // The backend deadline still applies when a cancellation cannot reach it.
      }
    }
  }

  Future<dynamic> request(
    String method,
    String path, [
    Object? body,
  ]) async {
    final timeout = switch (path) {
      '/assistant/chat' => const Duration(seconds: 55),
      '/symptom-analysis' => const Duration(seconds: 25),
      _ => const Duration(seconds: 20),
    };

    final session = token;
    final isChat = path == '/assistant/chat';
    final client = isChat
        ? (HttpClient()..connectionTimeout = const Duration(seconds: 8))
        : _http;
    if (isChat) _chatClient = client;
    try {
      final req = await client.openUrl(
        method,
        Uri.parse('$base$path'),
      );

      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.acceptHeader,
        'application/json',
      );

      if (session != token) {
        req.abort();
        throw const ApiException('Session changed. Please sign in again.');
      }
      if (session != null) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $session',
        );
      }

      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }

      final response = await req.close().timeout(timeout);

      final text =
          await response.transform(utf8.decoder).join().timeout(timeout);

      dynamic data;

      try {
        data = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {
        data = null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && session != null && session == token) {
          expire();
        }
        throw ApiException(
          requestError(response.statusCode, path,
              retryAfter: response.headers['retry-after']?.firstOrNull),
          statusCode: response.statusCode,
        );
      }

      return data;
    } on SocketException {
      throw ApiException(unavailable, connectionFailure: true);
    } on TlsException {
      throw const ApiException(
          'Secure connection failed. Check the server certificate and device clock.');
    } on HttpException {
      throw ApiException(unavailable, connectionFailure: true);
    } on TimeoutException {
      if (path == '/symptom-analysis') {
        throw const ApiException(
          'Symptom information took too long to load. Check your connection and retry. '
          'If you need immediate help, seek emergency assistance now.',
        );
      }
      throw ApiException(
        path == '/assistant/chat'
            ? 'The local AI took too long to respond. It may be loading or under CPU load. Please retry.'
            : 'Connection timed out. '
                'Check the backend and try again.',
        connectionFailure: true,
      );
    } finally {
      if (isChat) {
        if (identical(_chatClient, client)) _chatClient = null;
        client.close(force: true);
      }
    }
  }

  Future<Map<String, dynamic>> authenticate(
    String path,
    Map<String, dynamic> body,
  ) async {
    final data = Map<String, dynamic>.from(
      await request('POST', path, body),
    );

    final user = Map<String, dynamic>.from(data['user']);
    final jwt = data['token'] as String;
    // The authenticated response supplies identity. The expiry is only a local
    // lock deadline; the server still validates the bearer on every request.
    final claims = jsonDecode(utf8.decode(base64Url.decode(
      base64Url.normalize(jwt.split('.')[1]),
    )));
    final expiry =
        DateTime.fromMillisecondsSinceEpoch((claims['exp'] as int) * 1000);
    final remaining = expiry.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw const ApiException('Sign-in expired. Check your device clock.');
    }
    _patientId = user['role'] == 'PATIENT' ? user['id'] as String : null;
    _token = jwt;
    _expiry?.cancel();
    _expiry = Timer(remaining, expire);
    return user;
  }

  void logout() {
    _chatClient?.close(force: true);
    _chatClient = null;
    _expiry?.cancel();
    _token = null;
    _patientId = null;
  }
}
