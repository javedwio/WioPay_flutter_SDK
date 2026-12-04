import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

class _FakeSessions implements WioPaySessionProvider {
  int calls = 0;

  @override
  Future<WioPaySession> fetchSession() async {
    calls++;
    return WioPaySession(token: 'tok-$calls', username: 'test_merchant');
  }
}

CreateTransactionRequest _request({String orderId = 'order001'}) =>
    CreateTransactionRequest(
      amountMinor: 15000,
      currency: 'AED',
      orderId: orderId,
      appUtr: 'merchantRef123',
      description: 'Demo',
      customer: const CustomerDetails(
        firstName: 'Ali',
        lastName: 'Test',
        email: 'ali@example.com',
        isdCode: '+971',
        mobileNumber: '501234567',
      ),
    );

void main() {
  final config = WioPayConfig.localUat();

  test('createTransaction posts body with session headers', () async {
    late http.Request sent;
    final client = WioPayClient(
      config: config,
      sessionProvider: _FakeSessions(),
      httpClient: MockClient((req) async {
        sent = req;
        return http.Response(
          jsonEncode({
            'transactionUtr': 'txn_1',
            'responseStatus': 'CREATED',
            'redirectUri': 'https://pay.example/txn_1',
            'amount': '15000',
            'expiresIn': 59,
          }),
          200,
        );
      }),
    );

    final res = await client.createTransaction(_request());

    expect(sent.method, 'POST');
    expect(sent.url.toString(),
        'http://localhost:3000/api/uat/checkout/apis/v2/transactions');
    expect(sent.headers['Authorization'], 'Bearer tok-1');
    expect(sent.headers['X-Username'], 'test_merchant');
    final body = jsonDecode(sent.body) as Map<String, dynamic>;
    expect(body['amount'], '15000');
    expect(body['transactionType'], 'PURCHASE');
    expect(body['app'], {'appUtr': 'merchantRef123'});
    expect(body.containsKey('apiKey'), isFalse);
    expect(res.transactionUtr, 'txn_1');
    expect(res.redirectUri, Uri.parse('https://pay.example/txn_1'));
  });

  test('checkStatus prefers transactionUtr and parses status', () async {
    late Uri url;
    final client = WioPayClient(
      config: config,
      sessionProvider: _FakeSessions(),
      httpClient: MockClient((req) async {
        url = req.url;
        return http.Response(
          jsonEncode({
            'transactionUtr': 'txn_1',
            'responseStatus': 'CAPTURED',
            'instrumentDetails': {'number': '512345******2346'},
          }),
          200,
        );
      }),
    );

    final s = await client.checkStatus(transactionUtr: 'txn_1', appUtr: 'x');

    expect(url.queryParameters, {'transactionUtr': 'txn_1'});
    expect(s.isPaid, isTrue);
    expect(s.maskedCardNumber, '512345******2346');
  });

  test('session is cached and refreshed once on 401', () async {
    final sessions = _FakeSessions();
    final seen = <String?>[];
    final client = WioPayClient(
      config: config,
      sessionProvider: sessions,
      httpClient: MockClient((req) async {
        seen.add(req.headers['Authorization']);
        if (seen.length == 2) return http.Response('{}', 401);
        return http.Response('{"responseStatus":"PROCESSING"}', 200);
      }),
    );

    await client.checkStatus(appUtr: 'merchantRef123');
    await client.checkStatus(appUtr: 'merchantRef123');

    expect(seen, ['Bearer tok-1', 'Bearer tok-1', 'Bearer tok-2']);
    expect(sessions.calls, 2);
  });

  test('validation rejects bad input before any network call', () async {
    final sessions = _FakeSessions();
    final client = WioPayClient(
      config: config,
      sessionProvider: sessions,
      httpClient: MockClient((_) async => fail('should not send')),
    );

    expect(() => client.createTransaction(_request(orderId: 'bad-order-id!')),
        throwsA(isA<WioPayValidationException>()));
    expect(() => client.checkStatus(),
        throwsA(isA<WioPayValidationException>()));
    expect(sessions.calls, 0);
  });

  test('API error surfaces status and message, never the token', () async {
    final client = WioPayClient(
      config: config,
      sessionProvider: _FakeSessions(),
      httpClient: MockClient((_) async =>
          http.Response('{"responseMessage":"Invalid orderId"}', 400)),
    );

    final err = await client
        .checkStatus(transactionUtr: 'txn_x')
        .then<Object?>((_) => null, onError: (Object e) => e);

    expect(err, isA<WioPayApiException>());
    expect((err as WioPayApiException).statusCode, 400);
    expect(err.message, 'Invalid orderId');
    expect(err.toString(), isNot(contains('tok-')));
  });

  test('rejects redirectUrl with a query and missing addressLine2', () {
    CreateTransactionRequest withRedirect(String url) => CreateTransactionRequest(
          amountMinor: 100,
          currency: 'AED',
          orderId: 'order001',
          appUtr: 'merchantRef123',
          description: 'Demo',
          redirectUrl: Uri.parse(url),
          customer: const CustomerDetails(
            firstName: 'A', lastName: 'B', email: 'a@b.com',
            isdCode: '+971', mobileNumber: '501234567',
          ),
        );
    expect(() => withRedirect('http://localhost:5050/?appUtr=x').validate(),
        throwsA(isA<WioPayValidationException>()));
    expect(() => withRedirect('http://localhost:5050/').validate(), returnsNormally);

    final noLine2 = CreateTransactionRequest(
      amountMinor: 100, currency: 'AED', orderId: 'order001',
      appUtr: 'merchantRef123', description: 'Demo',
      customer: const CustomerDetails(
        firstName: 'A', lastName: 'B', email: 'a@b.com', isdCode: '+971',
        mobileNumber: '501234567',
        billingAddress: BillingAddress(
            addressLine1: '505', addressLine2: ' ', city: 'Dubai', countryCode: 'AE'),
      ),
    );
    expect(noLine2.validate, throwsA(isA<WioPayValidationException>()));
  });

  test('X-Trace-Id meets Wio Pay format rules', () async {
    final ids = <String>[];
    final client = WioPayClient(
      config: config,
      sessionProvider: _FakeSessions(),
      httpClient: MockClient((req) async {
        ids.add(req.headers['X-Trace-Id']!);
        return http.Response('{"responseStatus":"PROCESSING"}', 200);
      }),
    );
    for (var i = 0; i < 5; i++) {
      await client.checkStatus(appUtr: 'merchantRef123');
    }
    for (final id in ids) {
      expect(id, matches(RegExp(r'^[A-Za-z0-9._=-]{10,250}$')));
    }
  });

  test('session and customer toString redact secrets and PII', () {
    const s = WioPaySession(token: 'secret-token', username: 'u');
    expect(s.toString(), isNot(contains('secret-token')));
    expect(_request().customer.toString(), isNot(contains('ali@example.com')));
  });

  test('MerchantServerSessionProvider parses session and rejects bad ones',
      () async {
    final ok = MerchantServerSessionProvider(
      endpoint: Uri.parse('http://merchant/wiopay/session'),
      headers: {'Authorization': 'Bearer app-user'},
      httpClient: MockClient((req) async {
        expect(req.headers['Authorization'], 'Bearer app-user');
        return http.Response(
            '{"token":"t","username":"u","expiresAt":"2030-01-01T00:00:00Z"}',
            200);
      }),
    );
    final s = await ok.fetchSession();
    expect(s.token, 't');
    expect(s.isExpired, isFalse);

    final bad = MerchantServerSessionProvider(
      endpoint: Uri.parse('http://merchant/wiopay/session'),
      httpClient: MockClient((_) async => http.Response('{"username":"u"}', 200)),
    );
    expect(bad.fetchSession(), throwsA(isA<WioPaySessionException>()));
  });
}
