import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';

void main() {
  test('error messages hide exception details and untrusted retry headers', () {
    const marker = 'synthetic-private-marker';
    expect(userError(const FormatException(marker)), isNot(contains(marker)));
    expect(userError(StateError(marker)), isNot(contains(marker)));
    expect(requestError(429, '/auth/login', retryAfter: marker),
        isNot(contains(marker)));
    expect(requestError(429, '/caregiver/claim', retryAfter: '42'),
        contains('42 seconds'));
    expect(requestError(500, '/documents/$marker'), isNot(contains(marker)));
  });
  test('debug accepts adb reverse, emulator and LAN endpoints', () {
    for (final host in ['127.0.0.1', '10.0.2.2', '192.168.1.42']) {
      final endpoint = 'http://$host:8080/api';
      expect(Api.validateBase('$endpoint/', debug: true), endpoint);
      expect(() => Api.validateBase(endpoint, debug: false),
          throwsA(isA<ApiException>()));
    }
  });

  test('non-debug requires a secure backend without credentials or query', () {
    const endpoint = 'https://example.invalid:8443/api';
    expect(Api.validateBase(endpoint, debug: false), endpoint);
    for (final value in [
      '',
      '/api',
      'https:///api',
      'https://user@host/api',
      'https://host:65536/api',
      'https://bad host/api',
      '$endpoint?query',
      '$endpoint#fragment',
    ]) {
      expect(() => Api.validateBase(value, debug: false),
          throwsA(isA<ApiException>()),
          reason: value);
    }
  });
}
