import 'package:flutter_test/flutter_test.dart';
import 'package:wio_pay_sdk/src/checkout/checkout_page.dart';
import 'package:wio_pay_sdk/src/checkout/navigation_policy.dart';
import 'package:wio_pay_sdk/src/checkout/wio_pay_checkout.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

TransactionStatus _status(String s) =>
    TransactionStatus(transactionUtr: 'txn_1', responseStatus: s);

void main() {
  group('decideCheckoutNavigation', () {
    CheckoutNavigation main(String url) =>
        decideCheckoutNavigation(Uri.parse(url), isMainFrame: true);

    test('return URL ends the checkout, with Wio Pay query appended', () {
      expect(main('https://return.wiopay-sdk.invalid/checkout'), CheckoutNavigation.returned);
      expect(main('https://RETURN.wiopay-sdk.invalid/checkout?status=CAPTURED&transactionUtr=txn_1'),
          CheckoutNavigation.returned);
      expect(
          decideCheckoutNavigation(Uri.parse('https://return.wiopay-sdk.invalid/checkout'),
              isMainFrame: false),
          CheckoutNavigation.returned);
    });

    test('payment and 3-D Secure pages load', () {
      expect(main('https://bureaumeauat-acq-payment-checkout.creditpluspinelabs.com/views/transactions/txn_1'),
          CheckoutNavigation.allow);
      expect(main('https://acs.somebank.example/3ds/challenge'), CheckoutNavigation.allow);
    });

    test('lookalike return URLs are not treated as a return', () {
      expect(main('https://return.wiopay-sdk.invalid.evil.example/checkout'), CheckoutNavigation.allow);
      expect(main('https://return.wiopay-sdk.invalid/other'), CheckoutNavigation.allow);
      expect(main('http://return.wiopay-sdk.invalid/checkout'), CheckoutNavigation.block);
    });

    test('unsafe schemes are blocked', () {
      for (final url in [
        'javascript:alert(1)',
        'data:text/html,<script>alert(1)</script>',
        'file:///etc/passwd',
        'intent://scan/#Intent;scheme=zxing;end',
        'http://insecure.example/',
        'myapp://pay',
        'about:blank',
      ]) {
        expect(main(url), CheckoutNavigation.block, reason: url);
      }
    });

    test("merchant's redirectUrl is intercepted, with Wio Pay's query appended", () {
      final mine = Uri.parse('https://shop.example.com/payment/return');
      CheckoutNavigation nav(String u) =>
          decideCheckoutNavigation(Uri.parse(u), isMainFrame: true, returnUrl: mine);
      expect(nav('https://shop.example.com/payment/return?status=CAPTURED&transactionUtr=txn_1'),
          CheckoutNavigation.returned);
      expect(nav('https://SHOP.example.com/payment/return'), CheckoutNavigation.returned);
      // Not the return URL: normal rules apply.
      expect(nav('https://shop.example.com/other'), CheckoutNavigation.allow);
      expect(nav('https://shop.example.com.evil.example/payment/return'), CheckoutNavigation.allow);
      expect(nav('http://shop.example.com/payment/return'), CheckoutNavigation.block);
      // The SDK default is no longer the return URL once the merchant gives one.
      expect(nav('https://return.wiopay-sdk.invalid/checkout'), CheckoutNavigation.allow);
    });

    test('http return URL on localhost (development) is intercepted', () {
      final dev = Uri.parse('http://localhost:5050/');
      expect(
          decideCheckoutNavigation(Uri.parse('http://localhost:5050/?transactionUtr=txn_1'),
              isMainFrame: true, returnUrl: dev),
          CheckoutNavigation.returned);
      expect(
          decideCheckoutNavigation(Uri.parse('http://localhost:9999/'), isMainFrame: true, returnUrl: dev),
          CheckoutNavigation.block);
    });

    test('blank sub-frames are allowed', () {
      expect(decideCheckoutNavigation(Uri.parse('about:blank'), isMainFrame: false),
          CheckoutNavigation.allow);
      expect(decideCheckoutNavigation(Uri.parse('javascript:alert(1)'), isMainFrame: false),
          CheckoutNavigation.block);
    });
  });

  group('resolveCheckout', () {
    Future<WioPayCheckoutResult> run(CheckoutExit exit, List<Object> responses) {
      var i = 0;
      return resolveCheckout(
        exit: exit,
        transactionUtr: 'txn_1',
        appUtr: 'WIO123',
        attempts: 5,
        interval: Duration.zero,
        check: () async {
          final r = responses[i < responses.length ? i++ : responses.length - 1];
          if (r is Exception) throw r;
          return _status(r as String);
        },
      );
    }

    test('returned + CAPTURED → success', () async {
      final r = await run(CheckoutExit.returned, ['CAPTURED']);
      expect(r, isA<WioPayCheckoutSuccess>());
      expect(r.transactionUtr, 'txn_1');
      expect(r.appUtr, 'WIO123');
    });

    test('returned + AUTHORIZED → success', () async {
      expect(await run(CheckoutExit.returned, ['AUTHORIZED']), isA<WioPayCheckoutSuccess>());
    });

    test('returned: polls through pending and errors until final', () async {
      final r = await run(CheckoutExit.returned, [
        'CREATED',
        const WioPayNetworkException('timeout'),
        'DECLINED',
      ]);
      expect(r, isA<WioPayCheckoutFailure>());
      expect((r as WioPayCheckoutFailure).status.responseStatus, 'DECLINED');
    });

    test('returned but still pending after all attempts → pending', () async {
      final r = await run(CheckoutExit.returned, ['CREATED']);
      expect(r, isA<WioPayCheckoutPending>());
    });

    test('closed and not paid → cancelled', () async {
      final r = await run(CheckoutExit.closed, ['CREATED']);
      expect(r, isA<WioPayCheckoutCancelled>());
    });

    test('closed after paying → success, not cancelled', () async {
      expect(await run(CheckoutExit.closed, ['CAPTURED']), isA<WioPayCheckoutSuccess>());
    });

    test('completed with a final status → result without another call', () async {
      var calls = 0;
      final r = await resolveCheckout(
        exit: CheckoutExit.completed,
        finalStatus: _status('CAPTURED'),
        transactionUtr: 'txn_1',
        appUtr: 'WIO123',
        paymentUrl: Uri.parse('https://pay.example/txn_1'),
        check: () async {
          calls++;
          return _status('CAPTURED');
        },
      );
      expect(r, isA<WioPayCheckoutSuccess>());
      expect(r.paymentUrl, Uri.parse('https://pay.example/txn_1'));
      expect(calls, 0);
    });

    test('completed with DECLINED → failure', () async {
      final r = await resolveCheckout(
        exit: CheckoutExit.completed,
        finalStatus: _status('DECLINED'),
        transactionUtr: 'txn_1',
        appUtr: 'WIO123',
        check: () async => _status('DECLINED'),
      );
      expect(r, isA<WioPayCheckoutFailure>());
    });

    test('closed and status unavailable → pending with the error, never "not charged"', () async {
      final r = await run(CheckoutExit.closed, [const WioPayNetworkException('offline')]);
      expect(r, isA<WioPayCheckoutPending>());
      expect((r as WioPayCheckoutPending).status, isNull);
      expect(r.error, isA<WioPayNetworkException>());
    });

    test('closed while PROCESSING → cancelled, but not confirmed "not charged"', () async {
      final r = await run(CheckoutExit.closed, ['PROCESSING']);
      expect(r, isA<WioPayCheckoutCancelled>());
      expect((r as WioPayCheckoutCancelled).confirmedNotCharged, isFalse);
    });

    test('closed while CREATED → cancelled and confirmed not charged', () async {
      final r = await run(CheckoutExit.closed, ['CREATED']);
      expect((r as WioPayCheckoutCancelled).confirmedNotCharged, isTrue);
    });

    for (final failed in ['FAILED', 'DECLINED', 'CANCELLED', 'EXPIRED', 'ABORTED', 'REFUNDED']) {
      test('returned + $failed → failure with the reason', () async {
        final r = await run(CheckoutExit.returned, [failed]);
        expect(r, isA<WioPayCheckoutFailure>());
        expect((r as WioPayCheckoutFailure).status.responseStatus, failed);
      });
    }

    test('SETTLED counts as paid', () async {
      expect(await run(CheckoutExit.returned, ['SETTLED']), isA<WioPayCheckoutSuccess>());
    });

    test('permanent API error stops retrying at once → pending with the error', () async {
      var calls = 0;
      final r = await resolveCheckout(
        exit: CheckoutExit.returned,
        transactionUtr: 'txn_1',
        appUtr: 'WIO123',
        attempts: 5,
        interval: Duration.zero,
        check: () async {
          calls++;
          throw const WioPayApiException('Transaction UTR provided is not found', statusCode: 400);
        },
      );
      expect(calls, 1);
      expect(r, isA<WioPayCheckoutPending>());
      expect((r as WioPayCheckoutPending).error, isA<WioPayApiException>());
    });

    test('timed out with no final status → pending', () async {
      expect(await run(CheckoutExit.timedOut, ['PROCESSING']), isA<WioPayCheckoutPending>());
    });
  });

  group('redirectUrlProblem', () {
    test('accepts https and local http without query or fragment', () {
      expect(redirectUrlProblem(Uri.parse('https://shop.example.com/payment/return')), isNull);
      expect(redirectUrlProblem(Uri.parse('http://localhost:5050/')), isNull);
      expect(redirectUrlProblem(Uri.parse('http://10.0.2.2:8080/return')), isNull);
    });

    test('rejects unsafe or unusable URLs', () {
      for (final bad in [
        'http://shop.example.com/return',
        'myapp://payment',
        'javascript:alert(1)',
        'https://shop.example.com/return?order=1',
        'https://shop.example.com/#/return',
        '/relative/return',
      ]) {
        expect(redirectUrlProblem(Uri.parse(bad)), isNotNull, reason: bad);
      }
    });
  });

  group('TransactionStatus', () {
    test('status codes are matched case-insensitively', () {
      expect(_status('captured').isPaid, isTrue);
      expect(_status(' Aborted ').isFailed, isTrue);
      expect(_status('PROCESSING').isPending, isTrue);
      expect(_status('REFUNDED').isFinal, isTrue);
    });
  });

  group('WioPayException.isRetryable', () {
    test('network, timeouts, 5xx and 429 retry; 4xx and validation do not', () {
      expect(const WioPayNetworkException('x').isRetryable, isTrue);
      expect(const WioPayApiException('x', statusCode: 503).isRetryable, isTrue);
      expect(const WioPayApiException('x', statusCode: 429).isRetryable, isTrue);
      expect(const WioPayApiException('x', statusCode: 408).isRetryable, isTrue);
      expect(const WioPayApiException('x', statusCode: 400).isRetryable, isFalse);
      expect(const WioPayApiException('x', statusCode: 403).isRetryable, isFalse);
      expect(const WioPaySessionException('x', statusCode: 401).isRetryable, isFalse);
      expect(const WioPaySessionException('x').isRetryable, isTrue);
      expect(const WioPayValidationException('x').isRetryable, isFalse);
    });
  });

  test('copyWith replaces redirectUrl and keeps the rest', () {
    const req = CreateTransactionRequest(
      amountMinor: 100,
      currency: 'AED',
      orderId: 'ORD1',
      appUtr: 'WIO12345',
      description: 'd',
      customer: CustomerDetails(
          firstName: 'a', lastName: 'b', email: 'a@b.c', isdCode: '+971', mobileNumber: '5'),
    );
    final copy = req.copyWith(redirectUrl: checkoutReturnUrl);
    expect(copy.redirectUrl, checkoutReturnUrl);
    expect(copy.toJson()['app'], {'appUtr': 'WIO12345', 'redirectUrl': checkoutReturnUrl.toString()});
    expect(copy.toJson()['amount'], req.toJson()['amount']);
  });
}
