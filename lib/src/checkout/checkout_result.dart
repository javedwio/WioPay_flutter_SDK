import '../errors.dart';
import '../models/transaction_status.dart';

/// Outcome of [WioPayCheckout.openCheckout].
///
/// The outcome is always confirmed with Wio Pay (`checkStatus`) before it is
/// returned. It is never read from the payment page or a URL.
///
/// ```dart
/// switch (result) {
///   case WioPayCheckoutSuccess(:final status): // CAPTURED or AUTHORIZED
///   case WioPayCheckoutFailure(:final status): // FAILED, DECLINED, ...
///   case WioPayCheckoutCancelled():            // closed before paying
///   case WioPayCheckoutPending():              // no final state yet: poll later
/// }
/// ```
sealed class WioPayCheckoutResult {
  const WioPayCheckoutResult({
    required this.transactionUtr,
    required this.appUtr,
    this.paymentUrl,
  });

  /// Wio Pay transaction reference (`txn_…`). Use it with
  /// [WioPayClient.checkStatus] and to reconcile on your server.
  final String transactionUtr;

  /// Your reference from the request.
  final String appUtr;

  /// The Wio Pay Web View address for this payment. Valid for a few minutes
  /// after the transaction was created.
  final Uri? paymentUrl;
}

/// Payment taken (`CAPTURED`) or approved for later capture (`AUTHORIZED`).
final class WioPayCheckoutSuccess extends WioPayCheckoutResult {
  const WioPayCheckoutSuccess({
    required super.transactionUtr,
    required super.appUtr,
    super.paymentUrl,
    required this.status,
  });

  final TransactionStatus status;
}

/// Wio Pay reported a final failure (`FAILED`, `DECLINED`, `CANCELLED`,
/// `EXPIRED`, `ABORTED`), or the payment was refunded (`REFUNDED`). No money
/// is kept. `status.responseMessage` carries Wio Pay's reason.
final class WioPayCheckoutFailure extends WioPayCheckoutResult {
  const WioPayCheckoutFailure({
    required super.transactionUtr,
    required super.appUtr,
    super.paymentUrl,
    required this.status,
  });

  final TransactionStatus status;
}

/// The customer closed the payment screen before Wio Pay reported a final
/// status.
///
/// Wio Pay shows `PROCESSING` as soon as the payment page opens, so a closed
/// page cannot always be told apart from a card payment the bank is still
/// processing. Check [confirmedNotCharged] before telling the customer they
/// were not charged, and reconcile on your server (webhook or status check):
/// a late capture is still possible when it is false.
final class WioPayCheckoutCancelled extends WioPayCheckoutResult {
  const WioPayCheckoutCancelled({
    required super.transactionUtr,
    required super.appUtr,
    super.paymentUrl,
    required this.status,
  });

  /// Status at the time the customer closed the page.
  final TransactionStatus status;

  /// True when Wio Pay confirms nothing was submitted (status `CREATED`), so
  /// "you have not been charged" is safe to show.
  bool get confirmedNotCharged => status.responseStatus.trim().toUpperCase() == 'CREATED';
}

/// The outcome is not known yet. Do not tell the customer they were charged
/// or not charged; poll [WioPayClient.checkStatus] later and rely on your
/// server-side webhook. Happens when:
/// * the payment is still processing after "back to store";
/// * the status could not be fetched ([error] is set), including when the
///   customer closed the page;
/// * the SDK stopped waiting (timeout).
final class WioPayCheckoutPending extends WioPayCheckoutResult {
  const WioPayCheckoutPending({
    required super.transactionUtr,
    required super.appUtr,
    super.paymentUrl,
    this.status,
    this.error,
  });

  final TransactionStatus? status;

  /// Why the status could not be confirmed, when a status call failed.
  final WioPayException? error;

}
