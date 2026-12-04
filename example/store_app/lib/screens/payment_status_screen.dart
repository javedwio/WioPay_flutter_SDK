import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

import '../cart.dart';
import '../config.dart';
import '../merchant_api.dart';
import '../theme.dart';
import 'checkout_screen.dart';
import 'store_screen.dart';

/// Polls [WioPayClient.checkStatus] until the transaction reaches a final
/// state, then shows the result.
class PaymentStatusScreen extends StatefulWidget {
  const PaymentStatusScreen({
    super.key,
    required this.cart,
    this.appUtr,
    this.transactionUtr,
    this.paymentUrl,
    this.initialStatus,
    this.initialError,
  }) : assert(appUtr != null || transactionUtr != null);

  /// Shown until a status check succeeds (e.g. the SDK could not confirm).
  final String? initialError;

  /// Status already confirmed by the SDK. If final, no polling is needed.
  final TransactionStatus? initialStatus;

  final Cart cart;
  final String? appUtr;
  final String? transactionUtr;

  /// Set on mobile so the user can reopen the payment page.
  final Uri? paymentUrl;

  @override
  State<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends State<PaymentStatusScreen>
    with WidgetsBindingObserver {
  static const _pollEvery = Duration(seconds: 5);
  static const _maxPolls = 60; // ~5 minutes

  TransactionStatus? _status;
  String? _error;

  // Server-side verification of a paid result (anti-tampering).
  PaymentVerification? _verification;
  String? _verifyError;
  bool _verifying = false;
  bool _checking = false;
  int _polls = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _status = widget.initialStatus;
    _error = widget.initialError;
    if (_status == null || _status!.isPending) {
      _check();
    } else if (_status!.isPaid || _status!.isAuthorized) {
      _verify();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  // Coming back from the browser on mobile → check right away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isOpen) _check();
  }

  bool get _isOpen => _status == null || _status!.isPending;

  /// Never trust the app's view of a payment: ask our server, which checks
  /// Wio Pay directly and compares with the order it recorded.
  Future<void> _verify() async {
    final appUtr = _status?.appUtr ?? widget.appUtr;
    final utr = _status?.transactionUtr ?? widget.transactionUtr;
    if (_verifying || appUtr == null || utr == null) return;
    setState(() {
      _verifying = true;
      _verifyError = null;
    });
    try {
      final v = await merchantApi.verifyPayment(appUtr: appUtr, transactionUtr: utr);
      if (!mounted) return;
      setState(() => _verification = v);
      if (v.verified) widget.cart.clear();
    } catch (e) {
      if (mounted) setState(() => _verifyError = 'Could not verify the payment with our server. Please try again.');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    _timer?.cancel();
    setState(() => _checking = true);
    try {
      // ── SDK call 2: check the transaction status ────────────────────────
      final s = await wioPay.checkStatus(
        transactionUtr: widget.transactionUtr,
        appUtr: widget.appUtr,
      );
      if (!mounted) return;
      setState(() {
        _status = s;
        _error = null;
      });
      if (s.isPaid || s.isAuthorized) _verify();
    } on WioPayException catch (e) {
      if (!mounted) return;
      setState(() => _error = e is WioPayApiException
          ? 'Wio Pay returned ${e.statusCode}: ${e.message}'
          : e.message);
    } finally {
      if (mounted) {
        setState(() => _checking = false);
        if (_isOpen && ++_polls < _maxPolls) {
          _timer = Timer(_pollEvery, _check);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final code = s?.responseStatus.trim().toUpperCase();
    final (icon, title, color) = switch (s) {
      null => ('⏳', 'Checking payment…', WioColors.ink3),
      _ when (s.isPaid || s.isAuthorized) && _verification == null => ('⏳', 'Verifying payment…', WioColors.ink3),
      _ when (s.isPaid || s.isAuthorized) && !_verification!.verified =>
        ('⚠️', 'Payment could not be verified', WioColors.red),
      _ when s.isPaid => ('✅', 'Payment successful', WioColors.green),
      _ when s.isAuthorized => ('✅', 'Payment authorised', WioColors.green),
      _ when s.isRefunded => ('↩️', 'Payment refunded', WioColors.ink2),
      _ when code == 'DECLINED' => ('❌', 'Payment declined', WioColors.red),
      _ when code == 'EXPIRED' => ('⌛', 'Payment link expired', WioColors.red),
      _ when code == 'CANCELLED' || code == 'ABORTED' => ('❌', 'Payment cancelled', WioColors.red),
      _ when s.isFailed => ('❌', 'Payment failed', WioColors.red),
      _ => ('⏳', 'Confirming your payment…', WioColors.yellow),
    };
    final hint = switch (s) {
      _ when _verification != null && !_verification!.verified =>
        'Our records don\'t match this payment (${_verification!.problems.join(', ')}). Please contact support; do not pay again.',
      _ when s != null && (s.isFailed || s.isRefunded) => 'No money was taken. You can try again.',
      _ when s != null && s.isPending => 'We are still confirming this payment with your bank. Please don\'t pay again.',
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Payment'), automaticallyImplyLeading: false),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(icon, textAlign: TextAlign.center, style: const TextStyle(fontSize: 52)),
                    const SizedBox(height: 8),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
                    if (hint != null) ...[
                      const SizedBox(height: 6),
                      Text(hint, textAlign: TextAlign.center, style: const TextStyle(color: WioColors.ink3)),
                    ],
                    const SizedBox(height: 20),
                    if ((s?.appUtr ?? widget.appUtr) != null)
                      _kv('Your reference', (s?.appUtr ?? widget.appUtr)!),
                    if (s == null && widget.transactionUtr != null)
                      _kv('Transaction', widget.transactionUtr!),
                    if (s != null) ...[
                      _kv('Transaction', s.transactionUtr),
                      _kv('Status', s.responseStatus),
                      if (s.amountMinor != null) _kv('Amount', aed(s.amountMinor!)),
                      if (s.maskedCardNumber != null)
                        _kv('Card', '${s.cardScheme ?? ''} ${s.maskedCardNumber}'.trim()),
                      if (s.responseMessage != null) _kv('Message', s.responseMessage!),
                      if (_verification != null)
                        _kv('Merchant check', _verification!.verified ? 'Verified ✓' : 'Failed'),
                    ],
                    if (_verifyError != null) ...[
                      const SizedBox(height: 12),
                      Text(_verifyError!, style: const TextStyle(color: WioColors.red)),
                      TextButton(onPressed: _verifying ? null : _verify, child: const Text('Verify again')),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: WioColors.red)),
                    ],
                    const SizedBox(height: 20),
                    if (s != null && (s.isFailed || s.isRefunded)) ...[
                      FilledButton(
                        onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(builder: (_) => CheckoutScreen(cart: widget.cart)),
                        ),
                        child: const Text('Try again'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_isOpen) ...[
                      OutlinedButton.icon(
                        onPressed: _checking ? null : _check,
                        icon: _checking
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.refresh),
                        label: const Text('Check status now'),
                      ),
                      if (widget.paymentUrl != null) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => launchUrl(widget.paymentUrl!,
                              mode: LaunchMode.externalApplication, webOnlyWindowName: '_self'),
                          child: const Text('Reopen payment page'),
                        ),
                      ],
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => StoreScreen(cart: widget.cart)),
                        (_) => false,
                      ),
                      child: const Text('Back to store'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(k, style: const TextStyle(color: WioColors.ink3))),
          Expanded(child: SelectableText(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}
