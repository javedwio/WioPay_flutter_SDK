import 'package:flutter/material.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

import '../cart.dart';
import '../config.dart';
import '../merchant_api.dart';
import '../theme.dart';
import 'payment_status_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.cart});

  final Cart cart;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController(text: 'John');
  final _lastName = TextEditingController(text: 'Doe');
  final _email = TextEditingController(text: 'johndoe@example.com');
  final _mobile = TextEditingController(text: '501234567');
  final _address1 = TextEditingController(text: '505, Emaar Business Park');
  final _address2 = TextEditingController(text: 'The Greens, Sheikh Zayed Road');
  final _city = TextEditingController(text: 'Dubai');
  final _state = TextEditingController(text: 'Dubai');
  final _pin = TextEditingController(text: '00000');
  String _isd = '+971';
  String _country = 'AE';

  bool _paying = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_firstName, _lastName, _email, _mobile, _address1, _address2, _city, _state, _pin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pay() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _paying = true;
      _error = null;
    });

    final now = DateTime.now().millisecondsSinceEpoch;
    final appUtr = 'WIO$now'; // 16 chars, unique per attempt
    final names = widget.cart.items.keys.map((p) => p.name).join(', ');

    final request = CreateTransactionRequest(
        amountMinor: widget.cart.totalMinor,
        currency: 'AED',
        orderId: 'ORD$now',
        appUtr: appUtr,
        description: 'Wio Store - ${names.length > 50 ? names.substring(0, 50) : names}',
        // Our return URL: Wio Pay pushes the response here, and the SDK takes
        // control back at this point and hands us the confirmed result.
        redirectUrl: AppConfig.paymentReturnUrl,
        customer: CustomerDetails(
          firstName: _firstName.text.trim(),
          lastName: _lastName.text.trim(),
          email: _email.text.trim(),
          isdCode: _isd,
          mobileNumber: _mobile.text.trim(),
          billingAddress: BillingAddress(
            addressLine1: _address1.text.trim(),
            addressLine2: _address2.text.trim(),
            city: _city.text.trim(),
            state: _state.text.trim(),
            countryCode: _country,
            pinCode: _pin.text.trim(),
          ),
        ),
      );

    try {
      // Tell our server what this order should cost, so it can verify the
      // payment later against its own record (never against the app).
      await merchantApi.createOrder(appUtr: appUtr, amountMinor: request.amountMinor, currency: request.currency);
      if (!mounted) return;

      // ── One call on every platform ────────────────────────────────────────
      // Android/iOS: in-app WebView; returns here when the payment ends.
      // Web: the Wio Pay Web View opens in this same tab; the result arrives
      // in main() via handleCheckoutReturn() when the customer comes back.
      final result = await wioPay.openCheckout(context, request,
          options: const WioPayCheckoutOptions(title: 'Wio Pay checkout'));
      if (!mounted) return;

      // The app decides how to show each outcome.
      switch (result) {
        case WioPayCheckoutCancelled(:final confirmedNotCharged):
          setState(() => _error = confirmedNotCharged
              ? 'Payment cancelled. You have not been charged.'
              : 'Payment cancelled. If your card was charged, the amount will show in your order history '
                  'once confirmed, so please don\'t pay twice.');
        case WioPayCheckoutSuccess(:final status) || WioPayCheckoutFailure(:final status):
          await _showResult(result, status);
        case WioPayCheckoutPending(:final status, :final error):
          // Outcome unknown: never say "charged" or "not charged" here.
          // The status screen keeps polling until Wio Pay gives a final answer.
          final note = error != null
              ? 'We could not confirm the payment yet (${_describe(error)}). '
                  'Please don\'t pay again; we will keep checking.'
              : null;
          await _showResult(result, status, note: note);
      }
    } on WioPayException catch (e) {
      setState(() => _error = _describe(e));
    } catch (e) {
      // Never fail silently: show unexpected errors too.
      setState(() => _error = 'Could not start the payment. Please try again.');
      debugPrint('Checkout failed: $e');
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _showResult(WioPayCheckoutResult result, TransactionStatus? status, {String? note}) =>
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => PaymentStatusScreen(
          cart: widget.cart,
          appUtr: result.appUtr,
          transactionUtr: result.transactionUtr,
          paymentUrl: result.paymentUrl,
          initialStatus: status,
          initialError: note,
        ),
      ));

  String _describe(WioPayException e) => switch (e) {
        WioPaySessionException() =>
          'Could not get a payment session from the merchant server (${AppConfig.merchantServerUrl}). Is it running?',
        WioPayApiException(:final statusCode, :final message) =>
          'Wio Pay rejected the request ($statusCode): $message',
        WioPayNetworkException(:final message) => 'Network problem: $message',
        WioPayValidationException(:final message) => message,
      };

  @override
  Widget build(BuildContext context) {
    final forms = Form(
      key: _form,
      child: Column(children: [
        _Section(icon: '👤', title: 'Customer Information', children: [
          _row([_field(_firstName, 'First name'), _field(_lastName, 'Last name')]),
          _field(_email, 'Email address', validator: (v) => v != null && v.contains('@') ? null : 'Enter a valid email'),
          _row([
            DropdownButtonFormField<String>(
              initialValue: _isd,
              decoration: const InputDecoration(labelText: 'ISD code'),
              items: const ['+971', '+966', '+965', '+973', '+91']
                  .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                  .toList(),
              onChanged: (v) => _isd = v!,
            ),
            _field(_mobile, 'Mobile number'),
          ]),
        ]),
        const SizedBox(height: 16),
        _Section(icon: '📍', title: 'Shipping Address', children: [
          _field(_address1, 'Address line 1'),
          _field(_address2, 'Address line 2'),
          _row([_field(_city, 'City'), _field(_state, 'State / Emirate')]),
          _row([
            DropdownButtonFormField<String>(
              initialValue: _country,
              decoration: const InputDecoration(labelText: 'Country'),
              items: const {'AE': 'UAE', 'SA': 'Saudi Arabia', 'KW': 'Kuwait', 'BH': 'Bahrain', 'IN': 'India'}
                  .entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}')))
                  .toList(),
              onChanged: (v) => _country = v!,
            ),
            _field(_pin, 'Postal code', required: false),
          ]),
        ]),
        const SizedBox(height: 16),
        const _Section(icon: '💳', title: 'Payment Method', children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text('🔒', style: TextStyle(fontSize: 22)),
            title: Text('Hosted Checkout', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text("You'll be taken to Wio Pay's secure payment page"),
            trailing: Icon(Icons.radio_button_checked, color: WioColors.blue),
          ),
        ]),
        const SizedBox(height: 16),
        const _Banner(
          icon: '🔑',
          text: 'No merchant credentials in this app. The Wio Pay SDK gets a '
              'short-lived session from the merchant server, which keeps the '
              'username and API key.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          _Banner(icon: '⚠️', text: _error!, error: true),
        ],
      ]),
    );

    final summary = _Section(icon: '🧾', title: 'Order Summary', children: [
      for (final e in widget.cart.items.entries)
        Row(children: [
          Text(e.key.icon, style: const TextStyle(fontSize: 24)),
          const SizedBox(width: 10),
          Expanded(child: Text('${e.key.name}  × ${e.value}')),
          Text(aed(e.key.priceMinor * e.value),
              style: const TextStyle(fontWeight: FontWeight.w700, color: WioColors.blue)),
        ]),
      const Divider(),
      _kv('Subtotal', aed(widget.cart.totalMinor)),
      _kv('Shipping', 'FREE', valueColor: WioColors.green),
      _kv('Total', aed(widget.cart.totalMinor), bold: true),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _paying || widget.cart.isEmpty ? null : _pay,
        child: _paying
            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Text('🔒  Pay with Wio Pay'),
      ),
    ]);

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final content = wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: forms),
                const SizedBox(width: 20),
                Expanded(flex: 2, child: summary),
              ])
            : Column(children: [forms, const SizedBox(height: 16), summary]);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: content,
            ),
          ),
        );
      }),
    );
  }

  Widget _field(TextEditingController c, String label,
          {bool required = true, String? Function(String?)? validator}) =>
      TextFormField(
        controller: c,
        decoration: InputDecoration(labelText: required ? '$label *' : label),
        validator: validator ??
            (required ? (v) => (v == null || v.trim().isEmpty) ? 'Required' : null : null),
      );

  Widget _row(List<Widget> children) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ],
        ],
      );

  Widget _kv(String k, String v, {bool bold = false, Color? valueColor}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Text(k, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
          const Spacer(),
          Text(v,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  fontSize: bold ? 17 : 14,
                  color: valueColor)),
        ]),
      );
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, required this.children});

  final String icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Text(icon, style: const TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ]),
              const SizedBox(height: 14),
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                children[i],
              ],
            ],
          ),
        ),
      );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.error = false});

  final String icon;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: error ? const Color(0xFFFEF2F2) : WioColors.blueLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: error ? const Color(0xFFFECACA) : const Color(0xFFBFDBFE)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(icon),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: WioColors.ink2))),
        ]),
      );
}
