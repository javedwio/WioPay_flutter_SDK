import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wio_store_app/merchant_api.dart';

void main() {
  test('verifyPayment sends only references and reads the server verdict', () async {
    late Map<String, dynamic> sent;
    final api = MerchantApi(client: MockClient((req) async {
      expect(req.url.path, '/wiopay/verify');
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          jsonEncode({'verified': false, 'status': 'CAPTURED', 'problems': ['amount_mismatch']}), 200);
    }));

    final v = await api.verifyPayment(appUtr: 'WIO123456', transactionUtr: 'txn_abc12345');

    // The app never sends an amount for verification: the server uses its own order.
    expect(sent.keys, unorderedEquals(['appUtr', 'transactionUtr']));
    expect(v.verified, isFalse);
    expect(v.problems, ['amount_mismatch']);
  });

  test('verifyPayment fails loudly when the server cannot verify', () async {
    final api = MerchantApi(client: MockClient((_) async => http.Response('{"error":"verification_unavailable"}', 502)));
    expect(() => api.verifyPayment(appUtr: 'WIO123456', transactionUtr: 'txn_abc12345'), throwsException);
  });
}
