import 'package:flutter_test/flutter_test.dart';
import 'package:wio_pay_sdk/src/checkout/checkout_page.dart' show CheckoutExit;
import 'package:wio_pay_sdk/src/checkout/web_return.dart';

void main() {
  final now = DateTime.utc(2026, 12, 3, 12);
  PendingWebCheckout stored({String utr = 'txn_saved123', Duration age = const Duration(minutes: 2)}) =>
      PendingWebCheckout(
        transactionUtr: utr,
        appUtr: 'WIO123',
        paymentUrl: Uri.parse('https://pay.example/txn'),
        createdAt: now.subtract(age),
      );

  group('decideWebReturn', () {
    test('back from Wio Pay with the saved transaction → returned', () {
      final d = decideWebReturn(
        url: Uri.parse('https://shop.example/?status=CAPTURED&transactionUtr=txn_saved123'),
        stored: stored(),
        now: now,
      );
      expect(d?.exit, CheckoutExit.returned);
      expect(d?.transactionUtr, 'txn_saved123');
      expect(d?.appUtr, 'WIO123');
    });

    test('edited URL naming another transaction → the saved one is checked', () {
      final d = decideWebReturn(
        url: Uri.parse('https://shop.example/?status=CAPTURED&transactionUtr=txn_someoneelse'),
        stored: stored(),
        now: now,
      );
      expect(d?.transactionUtr, 'txn_saved123');
    });

    test('browser Back with a saved checkout → closed', () {
      final d = decideWebReturn(url: Uri.parse('https://shop.example/'), stored: stored(), now: now);
      expect(d?.exit, CheckoutExit.closed);
    });

    test('no saved record but valid reference → returned by reference', () {
      final d = decideWebReturn(
        url: Uri.parse('https://shop.example/?status=CAPTURED&transactionUtr=txn_abc12345'),
        stored: null,
        now: now,
      );
      expect(d?.exit, CheckoutExit.returned);
      expect(d?.transactionUtr, 'txn_abc12345');
    });

    test('normal page load → null', () {
      expect(decideWebReturn(url: Uri.parse('https://shop.example/'), stored: null, now: now), isNull);
    });

    test('stale saved record is ignored', () {
      expect(
        decideWebReturn(
          url: Uri.parse('https://shop.example/'),
          stored: stored(age: const Duration(hours: 2)),
          now: now,
        ),
        isNull,
      );
    });

    test('malformed or hostile reference is rejected', () {
      for (final bad in ['%3Cscript%3E', 'txn_1;drop', 'ab', '../etc/passwd']) {
        expect(
          decideWebReturn(url: Uri.parse('https://shop.example/?transactionUtr=$bad'), stored: null, now: now),
          isNull,
          reason: bad,
        );
      }
    });
  });

  test('parseReturnParams handles the double "?" Wio Pay adds and ignores status', () {
    final p = parseReturnParams(Uri.parse('https://shop.example/?ref=1?status=FAILED&transactionUtr=txn_abc12345'));
    expect(p.transactionUtr, 'txn_abc12345');
  });

  test('cleanReturnUrl removes only the Wio Pay parameters', () {
    expect(
      cleanReturnUrl(Uri.parse('http://localhost:5050/?status=CAPTURED&transactionUtr=txn_abc12345&lang=en#/cart')),
      Uri.parse('http://localhost:5050/?lang=en#/cart'),
    );
    expect(cleanReturnUrl(Uri.parse('https://shop.example/checkout')), Uri.parse('https://shop.example/checkout'));
  });

  test('webReturnUrlFor drops query and fragment', () {
    expect(webReturnUrlFor(Uri.parse('http://localhost:5050/shop?x=1#/cart')), Uri.parse('http://localhost:5050/shop'));
    expect(webReturnUrlFor(Uri.parse('https://shop.example')), Uri.parse('https://shop.example/'));
  });

  test('PendingWebCheckout round-trips and rejects junk', () {
    final s = stored();
    final back = PendingWebCheckout.tryDecode(s.encode());
    expect(back?.transactionUtr, s.transactionUtr);
    expect(back?.paymentUrl, s.paymentUrl);
    expect(PendingWebCheckout.tryDecode('not json'), isNull);
    expect(PendingWebCheckout.tryDecode('{"transactionUtr":"<x>"}'), isNull);
  });
}
