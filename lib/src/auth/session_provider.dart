import 'dart:convert';

import 'package:http/http.dart' as http;

import '../errors.dart';

/// A short-lived Wio Pay session issued by the merchant's server.
///
/// The merchant server exchanges its own `username` + `apiKey` for a bearer
/// token (`POST /v1/apis/tokens`) and hands only the result to the app.
class WioPaySession {
  const WioPaySession({
    required this.token,
    required this.username,
    this.expiresAt,
  });

  factory WioPaySession.fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    final username = json['username'];
    if (token is! String || token.isEmpty) {
      throw const WioPaySessionException('Session response has no "token"');
    }
    if (username is! String || username.isEmpty) {
      throw const WioPaySessionException('Session response has no "username"');
    }
    final expiresAt = json['expiresAt'];
    return WioPaySession(
      token: token,
      username: username,
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt) : null,
    );
  }

  /// Bearer token for the `Authorization` header.
  final String token;

  /// Sent as `X-Username`.
  final String username;

  /// When the token stops being valid. `null` = unknown; the client then
  /// reuses it until the API answers 401.
  final DateTime? expiresAt;

  bool get isExpired =>
      expiresAt != null &&
      DateTime.now().isAfter(expiresAt!.subtract(const Duration(seconds: 10)));

  // Never expose the token through toString (logs, crash reports).
  @override
  String toString() => 'WioPaySession(username: $username, token: <redacted>)';
}

/// Supplies sessions to the SDK. Implement this to plug in your own transport
/// (e.g. your existing authenticated API client).
abstract interface class WioPaySessionProvider {
  Future<WioPaySession> fetchSession();
}

/// Fetches a session from the merchant server with `POST [endpoint]`.
///
/// Expected response: `{"token": "...", "username": "...", "expiresAt": "ISO-8601"?}`.
/// Use [headers] to pass your own app-user auth so the merchant server only
/// issues sessions to signed-in users.
class MerchantServerSessionProvider implements WioPaySessionProvider {
  MerchantServerSessionProvider({
    required this.endpoint,
    this.headers = const {},
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) : _http = httpClient ?? http.Client();

  final Uri endpoint;
  final Map<String, String> headers;
  final Duration timeout;
  final http.Client _http;

  @override
  Future<WioPaySession> fetchSession() async {
    final http.Response res;
    try {
      res = await _http
          .post(endpoint, headers: {'Accept': 'application/json', ...headers})
          .timeout(timeout);
    } on Exception catch (e) {
      throw WioPaySessionException('Merchant server unreachable: ${e.runtimeType}');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw WioPaySessionException(
        'Merchant server returned ${res.statusCode}',
        statusCode: res.statusCode,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(res.body);
    } on FormatException {
      throw const WioPaySessionException('Merchant server returned invalid JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const WioPaySessionException('Merchant server returned invalid JSON');
    }
    return WioPaySession.fromJson(decoded);
  }
}
