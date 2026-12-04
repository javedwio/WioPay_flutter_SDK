import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';

/// Result of asking the merchant server to verify a payment.
class PaymentVerification {
  const PaymentVerification({required this.verified, required this.status, required this.problems});

  /// True only when Wio Pay's own record matches the order the server holds
  /// (paid, same reference, same amount and currency). Fulfil only then.
  final bool verified;
  final String status;
  final List<String> problems;
}

/// Calls to *your* backend (the sample merchant server). The app never
/// decides on its own that an order is paid.
class MerchantApi {
  MerchantApi({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  Uri _u(String path) => Uri.parse('${AppConfig.merchantServerUrl}$path');

  static const _json = {'Content-Type': 'application/json', 'Accept': 'application/json'};

  /// Before checkout: the server records what it expects to be paid.
  /// (Demo only: a real server prices the order itself from its catalogue.)
  Future<void> createOrder({required String appUtr, required int amountMinor, required String currency}) async {
    final r = await _http.post(_u('/orders'),
        headers: _json, body: jsonEncode({'appUtr': appUtr, 'amountMinor': amountMinor, 'currency': currency}));
    if (r.statusCode != 201) throw Exception('Could not create the order (${r.statusCode})');
  }

  /// After the SDK returns: the server asks Wio Pay directly and compares
  /// the answer with its own order record.
  Future<PaymentVerification> verifyPayment({required String appUtr, required String transactionUtr}) async {
    final r = await _http.post(_u('/wiopay/verify'),
        headers: _json, body: jsonEncode({'appUtr': appUtr, 'transactionUtr': transactionUtr}));
    if (r.statusCode != 200) throw Exception('Verification unavailable (${r.statusCode})');
    final d = jsonDecode(r.body) as Map<String, dynamic>;
    return PaymentVerification(
      verified: d['verified'] == true,
      status: '${d['status'] ?? ''}',
      problems: [for (final p in (d['problems'] as List? ?? const [])) '$p'],
    );
  }
}

final merchantApi = MerchantApi();
