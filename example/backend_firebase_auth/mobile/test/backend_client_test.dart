import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vmodal_firebase_auth_example/backend_client.dart';
import 'package:vmodal_sdk_flutter/vmodal_sdk_flutter.dart';

Matcher failsWith(BackendAuthFailure failure) => throwsA(
  isA<BackendAuthException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  final base = Uri.parse('http://backend.test');

  test('sends the Firebase ID token only to the backend', () async {
    late http.Request seen;
    final client = BackendClient(
      baseUri: base,
      idToken: () async => 'firebase-id-token',
      httpClient: MockClient((request) async {
        seen = request;
        return http.Response(jsonEncode({'uid': 'uid_a'}), 200);
      }),
    );
    expect(await client.me(), {'uid': 'uid_a'});
    expect(seen.url.toString(), 'http://backend.test/me');
    expect(seen.headers['Authorization'], 'Bearer firebase-id-token');
  });

  test('session request posts an empty body and selects nothing', () async {
    late http.Request seen;
    final client = BackendClient(
      baseUri: base,
      idToken: () async => 'firebase-id-token',
      httpClient: MockClient((request) async {
        seen = request;
        return http.Response(jsonEncode({'code': 'access_denied'}), 403);
      }),
    );
    await expectLater(
      client.createVmodalSession(),
      failsWith(BackendAuthFailure.accessDenied),
    );
    expect(seen.method, 'POST');
    expect(seen.url.path, '/vmodal/session');
    expect(seen.body, '{}');
  });

  test('signed-out user never reaches the backend', () async {
    var calls = 0;
    final client = BackendClient(
      baseUri: base,
      idToken: () async => null,
      httpClient: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      client.createVmodalSession(),
      failsWith(BackendAuthFailure.identityRejected),
    );
    expect(calls, 0);
  });

  test('network failure is temporary, not a sign-out', () async {
    final client = BackendClient(
      baseUri: base,
      idToken: () async => 'token',
      httpClient: MockClient((_) async => throw http.ClientException('down')),
    );
    await expectLater(
      client.createVmodalSession(),
      failsWith(BackendAuthFailure.unavailable),
    );
  });

  test('backend status codes map to SDK classifications', () {
    final cases = <int, BackendAuthFailure>{
      401: BackendAuthFailure.identityRejected,
      403: BackendAuthFailure.accessDenied,
      429: BackendAuthFailure.unavailable,
      503: BackendAuthFailure.unavailable,
      400: BackendAuthFailure.invalidResponse,
      200: BackendAuthFailure.invalidResponse,
    };
    for (final entry in cases.entries) {
      expect(
        () => parseSessionResponse(entry.key, null),
        failsWith(entry.value),
      );
    }
    expect(
      () => parseSessionResponse(502, {'code': 'issuer_contract_rejected'}),
      failsWith(BackendAuthFailure.invalidResponse),
    );
  });

  test('retry-after from a rate limit is kept', () async {
    final client = BackendClient(
      baseUri: base,
      idToken: () async => 'token',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({'code': 'rate_limited'}),
          429,
          headers: {'retry-after': '7'},
        ),
      ),
    );
    await expectLater(
      client.createVmodalSession(),
      throwsA(
        isA<BackendAuthException>().having(
          (e) => e.retryAfter,
          'retryAfter',
          const Duration(seconds: 7),
        ),
      ),
    );
  });
}
