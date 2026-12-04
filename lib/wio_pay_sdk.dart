/// Wio Pay Flutter SDK.
///
/// Operations:
///  * [WioPayCheckout.openCheckout] — Android/iOS: create a transaction, show
///    the payment page in an in-app WebView and return the confirmed result
///  * [WioPayClient.createTransaction] — hosted-checkout transaction
///  * [WioPayClient.checkStatus] — transaction details / status
///
/// The SDK never holds merchant credentials (username / apiKey). It obtains a
/// short-lived [WioPaySession] from the merchant's own server through a
/// [WioPaySessionProvider].
library;

export 'src/auth/session_provider.dart';
export 'src/checkout/checkout_result.dart';
export 'src/checkout/wio_pay_checkout.dart' show WioPayCheckout, WioPayCheckoutOptions;
export 'src/config.dart';
export 'src/errors.dart';
export 'src/models/create_transaction_request.dart';
export 'src/models/create_transaction_response.dart';
export 'src/models/transaction_status.dart';
export 'src/wio_pay_client.dart';
