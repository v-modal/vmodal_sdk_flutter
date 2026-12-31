import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:vmodal_sdk_flutter/vmodal_sdk_flutter.dart';

/// Returns the current Firebase ID token, or null when signed out.
typedef IdTokenSource = Future<String?> Function();

/// Failure from a plain backend call such as `/me`.
final class BackendException implements Exception {
  const BackendException(this.statusCode, this.code);
  final int statusCode;
  final String code;

  @override
  String toString() => 'BackendException($statusCode, $code)';
}

/// Calls the example backend with `Authorization: Bearer <Firebase ID token>`.
///
/// The Firebase token goes only to your backend. VModal receives the scoped
/// token that the backend returns, never the Firebase token.
final class BackendClient {
  BackendClient({
    required this.baseUri,
    required this.idToken,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final Uri baseUri;
  final IdTokenSource idToken;
  final Duration timeout;
  final http.Client _http;

  /// GET /me: proves the backend verified this user's Firebase token.
  Future<Map<String, Object?>> me() async {
    final response = await _send('GET', 'me');
    final json = _decode(response.body);
    if (response.statusCode != 200 || json == null) {
      final code = json?['code'];
      throw BackendException(
        response.statusCode,
        code is String ? code : 'unexpected_response',
      );
    }
    return json;
  }

  /// POST /vmodal/session: used as the SDK's `loadToken` callback. The SDK
  /// calls it again on renewal, so the backend re-checks identity each time.
  Future<ScopedTokenEnvelope> createVmodalSession() async {
    final http.Response response;
    try {
      response = await _send('POST', 'vmodal/session', body: '{}');
    } on BackendAuthException {
      rethrow;
    } on Object {
      // Network failure or timeout: temporary, keep the user signed in.
      throw const BackendAuthException(BackendAuthFailure.unavailable);
    }
    return parseSessionResponse(
      response.statusCode,
      _decode(response.body),
      retryAfter: _retryAfter(response.headers['retry-after']),
    );
  }

  void close() => _http.close();

  Future<http.Response> _send(
    String method,
    String path, {
    String? body,
  }) async {
    // getIdToken() refreshes the Firebase token when it is close to expiry.
    final token = await idToken();
    if (token == null || token.isEmpty) {
      throw const BackendAuthException(BackendAuthFailure.identityRejected);
    }
    final base = baseUri.path.replaceAll(RegExp(r'/+$'), '');
    final request = http.Request(method, baseUri.replace(path: '$base/$path'))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = body;
    }
    final streamed = await _http.send(request).timeout(timeout);
    return http.Response.fromStream(streamed).timeout(timeout);
  }
}

/// Maps backend HTTP status to the SDK's classified errors, so the SDK can tell
/// a signed-out user (401) from a policy denial (403) or a temporary outage.
ScopedTokenEnvelope parseSessionResponse(
  int status,
  Map<String, Object?>? json, {
  Duration? retryAfter,
}) {
  if (status == 401) {
    throw const BackendAuthException(BackendAuthFailure.identityRejected);
  }
  if (status == 403) {
    throw const BackendAuthException(BackendAuthFailure.accessDenied);
  }
  if (status == 502 && json?['code'] == 'issuer_contract_rejected') {
    throw const BackendAuthException(BackendAuthFailure.invalidResponse);
  }
  if (status == 429 || status >= 500) {
    throw BackendAuthException(
      BackendAuthFailure.unavailable,
      retryAfter: retryAfter,
    );
  }
  if (status != 200 || json == null) {
    throw const BackendAuthException(BackendAuthFailure.invalidResponse);
  }
  return ScopedTokenEnvelope.fromJson(json);
}

Map<String, Object?>? _decode(String body) {
  try {
    final value = jsonDecode(body);
    return value is Map<String, Object?> ? value : null;
  } on FormatException {
    return null;
  }
}

Duration? _retryAfter(String? value) {
  final seconds = int.tryParse(value ?? '');
  if (seconds == null || seconds < 0) return null;
  return Duration(seconds: seconds > 900 ? 900 : seconds);
}
