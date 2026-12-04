import 'package:flutter/material.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

import 'cart.dart';
import 'config.dart';
import 'screens/payment_status_screen.dart';
import 'screens/store_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Web: the Wio Pay Web View opens in this same tab. When Wio Pay sends the
  // customer back, the SDK confirms the payment and returns the result here
  // (null on a normal page load, and always null on mobile).
  WioPayCheckoutResult? returned;
  try {
    returned = await wioPay.handleCheckoutReturn();
  } on WioPayException {
    returned = null;
  }

  runApp(WioStoreApp(cart: Cart(), returned: returned));
}

class WioStoreApp extends StatelessWidget {
  const WioStoreApp({super.key, required this.cart, this.returned});

  final Cart cart;
  final WioPayCheckoutResult? returned;

  @override
  Widget build(BuildContext context) {
    final r = returned;
    return MaterialApp(
      title: 'Wio Store',
      debugShowCheckedModeBanner: false,
      theme: buildWioTheme(),
      home: switch (r) {
        null => StoreScreen(cart: cart),
        WioPayCheckoutCancelled(:final confirmedNotCharged) => StoreScreen(
            cart: cart,
            notice: confirmedNotCharged
                ? 'Payment cancelled. You have not been charged.'
                : 'Payment cancelled. If your card was charged, it will show in your orders once confirmed.',
          ),
        _ => PaymentStatusScreen(
            cart: cart,
            appUtr: r.appUtr.isEmpty ? null : r.appUtr,
            transactionUtr: r.transactionUtr,
            initialStatus: switch (r) {
              WioPayCheckoutSuccess(:final status) || WioPayCheckoutFailure(:final status) => status,
              WioPayCheckoutPending(:final status) => status,
              _ => null,
            },
          ),
      },
    );
  }
}
