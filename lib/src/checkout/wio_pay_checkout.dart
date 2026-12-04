import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../errors.dart';
import '../models/create_transaction_request.dart';
import '../models/transaction_status.dart';
import '../wio_pay_client.dart';
import 'checkout_page.dart';
import 'checkout_result.dart';
import 'navigation_policy.dart';
import 'web_page.dart';
import 'web_return.dart';

/// Options for [WioPayCheckout.openCheckout].
class WioPayCheckoutOptions {
  const WioPayCheckoutOptions({
    this.title = 'Wio Pay',
    this.confirmCancel = true,
    this.livePollInterval = const Duration(seconds: 2),
    this.statusPollAttempts = 5,
    this.statusPollInterval = const Duration(seconds: 2),
    this.timeout = const Duration(minutes: 15),
  });

  /// App bar title of the payment screen (mobile).
  final String title;

  /// Ask "Cancel payment?" before closing the payment screen (mobile).
  final bool confirmCancel;

  /// While the payment page is open, how often to ask Wio Pay for the status.
  /// The page closes itself as soon as the status is final, so the customer
  /// never has to tap "back to store".
  final Duration livePollInterval;

  /// After the customer comes back ("back to store" on mobile, or the return
  /// to your page on web), how many status checks to make while pending.
  final int statusPollAttempts;

  /// Delay between those checks.
  final Duration statusPollInterval;

  /// Mobile: close the payment page and return [WioPayCheckoutPending] if
  /// Wio Pay reports no final status within this time.
  final Duration timeout;
}

/// In-app checkout, Razorpay style: one call, one result.
///
/// ```dart
/// final result = await wioPay.openCheckout(context, request);
/// switch (result) {
///   case WioPayCheckoutSuccess(): ...
///   case WioPayCheckoutFailure(): ...
///   case WioPayCheckoutCancelled(): ...
///   case WioPayCheckoutPending(): ...
/// }
/// ```
///
/// Whatever the result, confirm it from your server before fulfilling the
/// order (see the integration guide, "Verify the payment").
extension WioPayCheckout on WioPayClient {
  /// Creates the transaction and shows the Wio Pay Web View.
  ///
  /// * **Android / iOS:** a full-screen in-app WebView. Returns the outcome
  ///   confirmed with Wio Pay; the page closes by itself on a final status.
  /// * **Web:** the Wio Pay Web View opens **in the same tab** (no new tab or
  ///   popup). The returned future never completes, because the page unloads.
  ///   When Wio Pay sends the customer back, call [handleCheckoutReturn] at
  ///   app start to get the result.
  ///
  /// Pass your return URL as `request.redirectUrl`: Wio Pay pushes the
  /// response there (`?status=…&transactionUtr=…`), and the SDK takes control
  /// back at that point:
  /// * mobile: the WebView stops the navigation to it (it is never loaded),
  ///   closes, confirms the status and returns the result;
  /// * web: Wio Pay brings the tab back to it; that page calls
  ///   [handleCheckoutReturn], which confirms and returns the result. Use a
  ///   page of this Flutter web app (same origin), e.g. `https://shop.example/`.
  /// Without one, the SDK uses its own (mobile: a reserved URL; web: the
  /// current page). Must be `https` (http only for localhost), no query or
  /// fragment, else [WioPayValidationException].
  ///
  /// Throws a [WioPayException] if the transaction cannot be created.
  Future<WioPayCheckoutResult> openCheckout(
    BuildContext context,
    CreateTransactionRequest request, {
    WioPayCheckoutOptions options = const WioPayCheckoutOptions(),
  }) async {
    // The merchant's redirectUrl is where Wio Pay pushes the response; the SDK
    // takes control back there. Without one, use the SDK default.
    final given = request.redirectUrl;
    if (given != null) {
      final problem = redirectUrlProblem(given);
      if (problem != null) throw WioPayValidationException(problem);
    }
    final returnUrl = given ?? (kIsWeb ? webReturnUrlFor(currentPageUrl()) : checkoutReturnUrl);
    final txn = await createTransaction(request.copyWith(redirectUrl: returnUrl));
    final paymentUrl = txn.redirectUri;
    if (paymentUrl == null || paymentUrl.scheme != 'https') {
      throw const WioPayNetworkException('Wio Pay returned no secure payment page');
    }
    Future<TransactionStatus> check() => checkStatus(transactionUtr: txn.transactionUtr);

    if (kIsWeb) {
      // Remember which payment this tab is leaving for, then go there.
      writeSession(
        pendingCheckoutKey,
        PendingWebCheckout(
          transactionUtr: txn.transactionUtr,
          appUtr: request.appUtr,
          paymentUrl: paymentUrl,
          createdAt: DateTime.now(),
        ).encode(),
      );
      navigatePageTo(paymentUrl);
      return Completer<WioPayCheckoutResult>().future; // the page unloads
    }

    if (!context.mounted) {
      return WioPayCheckoutPending(
          transactionUtr: txn.transactionUtr, appUtr: request.appUtr, paymentUrl: paymentUrl);
    }
    final exited = await Navigator.of(context).push<CheckoutExitResult>(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => CheckoutPage(
            paymentUrl: paymentUrl,
            returnUrl: returnUrl,
            title: options.title,
            confirmCancel: options.confirmCancel,
            checkStatus: check,
            pollInterval: options.livePollInterval,
            timeout: options.timeout,
          ),
        )) ??
        const CheckoutExitResult(CheckoutExit.closed);

    return resolveCheckout(
      exit: exited.exit,
      finalStatus: exited.finalStatus,
      earlierError: exited.error,
      transactionUtr: txn.transactionUtr,
      appUtr: request.appUtr,
      paymentUrl: paymentUrl,
      check: check,
      attempts: options.statusPollAttempts,
      interval: options.statusPollInterval,
    );
  }

  /// Web only. Call once when your app starts (before choosing the first
  /// screen). Returns the confirmed result when this page load is the return
  /// from the Wio Pay Web View, otherwise null (also always null on mobile).
  ///
  /// * Wio Pay sent the customer back → the payment is confirmed with the
  ///   status API (the `status` in the URL is ignored).
  /// * The customer used the browser's Back button → treated as closing the
  ///   page (one status check).
  ///
  /// The Wio Pay parameters are removed from the address bar, so a refresh
  /// does not repeat this.
  Future<WioPayCheckoutResult?> handleCheckoutReturn({
    WioPayCheckoutOptions options = const WioPayCheckoutOptions(),
  }) async {
    if (!kIsWeb) return null;
    final url = currentPageUrl();
    final stored = PendingWebCheckout.tryDecode(readSession(pendingCheckoutKey));
    final decision = decideWebReturn(url: url, stored: stored, now: DateTime.now());

    removeSession(pendingCheckoutKey);
    final cleaned = cleanReturnUrl(url);
    if (cleaned != url) replacePageUrl(cleaned);
    if (decision == null) return null;

    return resolveCheckout(
      exit: decision.exit,
      transactionUtr: decision.transactionUtr,
      appUtr: decision.appUtr,
      paymentUrl: stored?.paymentUrl,
      check: () => checkStatus(transactionUtr: decision.transactionUtr),
      attempts: options.statusPollAttempts,
      interval: options.statusPollInterval,
    );
  }
}

/// Turns how the payment page was left into a confirmed result.
///
/// The status always comes from Wio Pay ([finalStatus] or [check]), never
/// from the page. Visible for testing.
@visibleForTesting
Future<WioPayCheckoutResult> resolveCheckout({
  required CheckoutExit exit,
  required String transactionUtr,
  required String appUtr,
  required Future<TransactionStatus> Function() check,
  TransactionStatus? finalStatus,
  WioPayException? earlierError,
  Uri? paymentUrl,
  int attempts = 5,
  Duration interval = const Duration(seconds: 2),
}) async {
  WioPayCheckoutResult? fromStatus(TransactionStatus s) {
    if (s.isPaid || s.isAuthorized) {
      return WioPayCheckoutSuccess(
          transactionUtr: transactionUtr, appUtr: appUtr, paymentUrl: paymentUrl, status: s);
    }
    if (s.isFailed || s.isRefunded) {
      return WioPayCheckoutFailure(
          transactionUtr: transactionUtr, appUtr: appUtr, paymentUrl: paymentUrl, status: s);
    }
    return null;
  }

  if (finalStatus != null) {
    final r = fromStatus(finalStatus);
    if (r != null) return r;
  }

  // Closed or timed out: one check catches "paid, then closed". After
  // "back to store", give a still-processing payment a few more checks.
  final tries = exit == CheckoutExit.returned || exit == CheckoutExit.completed
      ? attempts.clamp(1, 60)
      : 1;
  TransactionStatus? last = finalStatus;
  WioPayException? error = earlierError;

  for (var i = 0; i < tries; i++) {
    if (i > 0) await Future<void>.delayed(interval);
    try {
      last = await check();
      error = null;
    } on WioPayException catch (e) {
      error = e;
      if (!e.isRetryable) break; // e.g. 400 / 403: retrying will not help
      continue;
    }
    final r = fromStatus(last);
    if (r != null) return r;
  }

  // Closed with a known, non-final status → Cancelled. Its
  // `confirmedNotCharged` says whether "not charged" is safe to show.
  if (exit == CheckoutExit.closed && last != null) {
    return WioPayCheckoutCancelled(
        transactionUtr: transactionUtr, appUtr: appUtr, paymentUrl: paymentUrl, status: last);
  }
  return WioPayCheckoutPending(
      transactionUtr: transactionUtr,
      appUtr: appUtr,
      paymentUrl: paymentUrl,
      status: last,
      error: last == null ? error : null);
}
