import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../errors.dart';
import '../models/transaction_status.dart';
import 'navigation_policy.dart';

/// How the checkout screen was left.
enum CheckoutExit {
  /// Wio Pay reported a final status while the page was open; the SDK closed
  /// the page itself. The customer did not have to tap anything.
  completed,

  /// Wio Pay redirected to the return URL (customer tapped "back to store").
  returned,

  /// The customer closed the screen.
  closed,

  /// No final status within the time limit; the SDK closed the screen.
  timedOut,
}

/// What the checkout screen hands back.
class CheckoutExitResult {
  const CheckoutExitResult(this.exit, {this.finalStatus, this.error});

  final CheckoutExit exit;

  /// Set for [CheckoutExit.completed]: the final status Wio Pay reported.
  final TransactionStatus? finalStatus;

  /// A status call failed with an error that will not go away by retrying;
  /// live polling stopped (the return URL still works).
  final WioPayException? error;
}

/// Full-screen in-app WebView showing the hosted payment page.
///
/// While open it asks Wio Pay for the status every [pollInterval]. As soon as
/// the status is final (paid, authorized or failed) it closes itself, so the
/// customer never has to tap "back to store". It never reads the outcome from
/// the page or the URL.
class CheckoutPage extends StatefulWidget {
  const CheckoutPage({
    super.key,
    required this.paymentUrl,
    required this.returnUrl,
    required this.title,
    required this.confirmCancel,
    required this.checkStatus,
    required this.pollInterval,
    required this.timeout,
  });

  final Uri paymentUrl;

  /// Where Wio Pay pushes the response (the merchant's `redirectUrl`, or the
  /// SDK default). Navigations to it are stopped and end the checkout.
  final Uri returnUrl;
  final String title;
  final bool confirmCancel;
  final Future<TransactionStatus> Function() checkStatus;
  final Duration pollInterval;

  /// Close the screen if no final status arrives within this time.
  final Duration timeout;

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  late final WebViewController _controller;
  Timer? _pollTimer;
  Timer? _timeoutTimer;
  bool _polling = false;
  WioPayException? _fatalError;
  int _progress = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted) // the payment page needs JS
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onNavigationRequest: (request) {
          final url = Uri.tryParse(request.url);
          if (url == null) return NavigationDecision.prevent;
          switch (decideCheckoutNavigation(url, isMainFrame: request.isMainFrame, returnUrl: widget.returnUrl)) {
            case CheckoutNavigation.returned:
              _finish(const CheckoutExitResult(CheckoutExit.returned));
              return NavigationDecision.prevent;
            case CheckoutNavigation.block:
              return NavigationDecision.prevent;
            case CheckoutNavigation.allow:
              return NavigationDecision.navigate;
          }
        },
        // Fallback for platforms that report a server redirect only as a URL
        // change rather than a navigation request.
        onUrlChange: (change) => _checkReturned(change.url),
        onWebResourceError: (error) {
          if (error.isForMainFrame ?? true) _checkReturned(error.url);
        },
      ))
      ..loadRequest(widget.paymentUrl);
    _pollTimer = Timer.periodic(widget.pollInterval, (_) => _poll());
    _timeoutTimer = Timer(widget.timeout, () => _finish(const CheckoutExitResult(CheckoutExit.timedOut)));
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _timeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_polling || _done) return;
    _polling = true;
    try {
      final s = await widget.checkStatus();
      if (s.isFinal) {
        _finish(CheckoutExitResult(CheckoutExit.completed, finalStatus: s));
      }
    } on WioPayException catch (e) {
      if (!e.isRetryable) {
        // Will not fix itself (e.g. 400, 403). Stop polling; the customer can
        // still finish, and "back to store" still closes the page.
        _fatalError = e;
        _pollTimer?.cancel();
      }
    } finally {
      _polling = false;
    }
  }

  void _checkReturned(String? raw) {
    final url = raw == null ? null : Uri.tryParse(raw);
    if (url != null &&
        decideCheckoutNavigation(url, isMainFrame: true, returnUrl: widget.returnUrl) ==
            CheckoutNavigation.returned) {
      _finish(const CheckoutExitResult(CheckoutExit.returned));
    }
  }

  void _finish(CheckoutExitResult result) {
    if (_done || !mounted) return;
    _done = true;
    _pollTimer?.cancel();
    _timeoutTimer?.cancel();
    final nav = Navigator.of(context);
    // Close the "Cancel payment?" dialog first if it is showing.
    nav.popUntil((route) => route is! DialogRoute);
    nav.pop(result.error != null || _fatalError == null
        ? result
        : CheckoutExitResult(result.exit, finalStatus: result.finalStatus, error: _fatalError));
  }

  Future<void> _requestClose() async {
    if (_done) return;
    if (widget.confirmCancel) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel payment?'),
          content: const Text(
              'If you have already paid, you will not be charged twice. '
              'We will check the payment status for you.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Continue paying')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel payment')),
          ],
        ),
      );
      if (leave != true) return;
    }
    _finish(const CheckoutExitResult(CheckoutExit.closed));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false, // back button = close, with confirmation
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: _requestClose,
          ),
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 2),
                )
              : null,
        ),
        body: WebViewWidget(controller: _controller),
      ),
    );
  }
}
