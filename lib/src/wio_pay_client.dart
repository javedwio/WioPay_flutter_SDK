import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'auth/session_provider.dart';
import 'config.dart';
import 'errors.dart';
import 'models/create_transaction_request.dart';
import 'models/create_transaction_response.dart';
import 'models/transaction_status.dart';

/// Entry point of the SDK.
///
/// ```dart
/// final wioPay = WioPayClient(
///   config: WioPayConfig.localUat(),
///   sessionProvider: MerchantServerSessionProvider(
///     endpoint: Uri.parse('https://merchant.example.com/wiopay/session'),
///   ),
/// );
/// ```
class WioPayClient {
  WioPayClient({
    required this.config,
    required WioPaySessionProvider sessionProvider,
    http.Client? httpClient,
  })  : _sessionProvider = sessionProvider,
        _http = httpClient ?? http.Client();

  static const _transactionsPath = '/checkout/apis/v2/transactions';

  final WioPayConfig config;
  final WioPaySessionProvider _sessionProvider;
  final http.Client _http;
  final _rng = Random();

  WioPaySession? _session;
  Future<WioPaySession>? _inFlight;

  /// Creates a hosted-checkout transaction. Send the customer to
  /// [CreateTransactionResponse.redirectUri] to pay.
  Future<CreateTransactionResponse> createTransaction(
    CreateTransactionRequest request,
  ) async {
    request.validate();
    final body = jsonEncode(request.toJson());
    final json = await _send(
      (headers) => _http.post(
        config.resolve(_transactionsPath),
        headers: headers,
        body: body,
      ),
    );
    return CreateTransactionResponse.fromJson(json);
  }

  /// Returns the current state of a transaction. Pass [transactionUtr]
  /// (preferred, `txn_…`) or the [appUtr] you used when creating it.
  Future<TransactionStatus> checkStatus({
    String? transactionUtr,
    String? appUtr,
  }) async {
    final query = <String, String>{
      if (transactionUtr != null && transactionUtr.isNotEmpty)
        'transactionUtr': transactionUtr
      else if (appUtr != null && appUtr.isNotEmpty)
        'appUtr': appUtr,
    };
    if (query.isEmpty) {
      throw const WioPayValidationException(
          'Provide transactionUtr or appUtr');
    }
    final json = await _send(
      (headers) =>
          _http.get(config.resolve(_transactionsPath, query), headers: headers),
    );
    return TransactionStatus.fromJson(json);
  }

  /// Drops the cached session so the next call fetches a new one
  /// (e.g. on user logout).
  void clearSession() => _session = null;

  void close() => _http.close();

  // ── internals ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function(Map<String, String> headers) call,
  ) async {
    var res = await _attempt(call, await _getSession());
    if (res.statusCode == 401) {
      // Token expired or revoked: get a fresh one from the merchant server once.
      _session = null;
      res = await _attempt(call, await _getSession());
    }
    return _decode(res);
  }

  Future<http.Response> _attempt(
    Future<http.Response> Function(Map<String, String> headers) call,
    WioPaySession session,
  ) async {
    try {
      return await call({
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer ${session.token}',
        'X-Username': session.username,
        'X-Trace-Id': _traceId(),
      }).timeout(config.timeout);
    } on TimeoutException {
      throw const WioPayNetworkException('Request timed out');
    } on http.ClientException catch (e) {
      throw WioPayNetworkException('Network error: ${e.message}');
    }
  }

  Future<WioPaySession> _getSession() {
    final cached = _session;
    if (cached != null && !cached.isExpired) return Future.value(cached);
    // Share one merchant-server round trip between concurrent calls.
    return _inFlight ??= _sessionProvider.fetchSession().then((s) {
      _session = s;
      return s;
    }).whenComplete(() => _inFlight = null);
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } on FormatException {
      json = null;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw WioPayApiException(
        json?['responseMessage'] as String? ??
            json?['message'] as String? ??
            'HTTP ${res.statusCode}',
        statusCode: res.statusCode,
        body: json,
      );
    }
    if (json == null) {
      throw const WioPayNetworkException('Unexpected non-JSON response');
    }
    return json;
  }

  /// Wio Pay requires 10–250 chars of `[A-Za-z0-9._=-]`.
  /// Note: keep the bound below 2^31 — on web `1 << 32` is 0 (JS shift
  /// semantics), which made `nextInt` throw.
  String _traceId() =>
      'sdk-${DateTime.now().millisecondsSinceEpoch}-${_rng.nextInt(0x7fffffff).toRadixString(16)}';
}
