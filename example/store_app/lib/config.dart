import 'package:flutter/foundation.dart';
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

/// Override at run time, e.g. on an Android emulator:
///   --dart-define=WIOPAY_BASE_URL=http://10.0.2.2:3000/api/uat
///   --dart-define=MERCHANT_SERVER_URL=http://10.0.2.2:4100
abstract final class AppConfig {
  static const wioPayBaseUrl = String.fromEnvironment(
    'WIOPAY_BASE_URL',
    defaultValue: 'http://localhost:3000/api/uat',
  );

  static const merchantServerUrl = String.fromEnvironment(
    'MERCHANT_SERVER_URL',
    defaultValue: 'http://localhost:4100',
  );

  /// Mobile: your return URL. The SDK intercepts it inside the WebView, so it
  /// is never loaded; use a URL on your own domain.
  static const mobileReturnUrl = String.fromEnvironment(
    'PAYMENT_RETURN_URL',
    defaultValue: 'https://shop.example.com/payment/return',
  );

  /// Where Wio Pay pushes the payment response (`?status=…&transactionUtr=…`).
  /// The SDK takes control back there and hands the app the result.
  /// Web: a page of this app (it calls handleCheckoutReturn on start).
  static Uri get paymentReturnUrl =>
      kIsWeb ? Uri.parse('${Uri.base.origin}/') : Uri.parse(mobileReturnUrl);
}

/// One SDK client for the whole app. No Wio Pay credentials here — the
/// merchant server hands out short-lived sessions.
final wioPay = WioPayClient(
  config: WioPayConfig(baseUrl: Uri.parse(AppConfig.wioPayBaseUrl)),
  sessionProvider: MerchantServerSessionProvider(
    endpoint: Uri.parse('${AppConfig.merchantServerUrl}/wiopay/session'),
    // In a real app, pass your signed-in user's token so the merchant server
    // only issues Wio Pay sessions to authenticated customers:
    // headers: {'Authorization': 'Bearer $appUserToken'},
  ),
);
