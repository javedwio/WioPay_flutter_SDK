# wio_pay_sdk

Flutter SDK for Wio Pay hosted checkout. It supports two operations:

| SDK method | Wio Pay API |
|---|---|
| `createTransaction` | `POST /checkout/apis/v2/transactions` |
| `checkStatus` | `GET /checkout/apis/v2/transactions?transactionUtr=…` or `?appUtr=…` |

By default it talks to the local proxy at `http://localhost:3000/api/uat`.

## Credentials stay on the merchant server

The app never holds the Wio Pay `username` or `apiKey`.

```
Flutter app ──POST /wiopay/session──▶ Merchant server  (holds username + apiKey)
     │                                      │ POST /v1/apis/tokens
     │◀──── { token, username, expiresAt } ─┘
     │
     └── Bearer token ──▶ localhost:3000/api/uat/checkout/apis/v2/transactions
```

### Merchant server contract

`POST /wiopay/session` (protect it with your own app-user auth) must return:

```json
{ "token": "<Wio Pay bearer token>", "username": "<merchant username>", "expiresAt": "2026-11-25T13:00:00Z" }
```

`expiresAt` is optional. The SDK caches the session, and on a 401 it fetches a new one and retries once.

A reference server is in [example/merchant_server/server.js](example/merchant_server/server.js). It needs no dependencies and Node 18 or later:

```bash
WIOPAY_USERNAME=... WIOPAY_API_KEY=... node example/merchant_server/server.js
```

## Installation

Add the SDK to your app's `pubspec.yaml`, pinned to a release tag:

```yaml
dependencies:
  wio_pay_sdk:
    git:
      url: https://github.com/javedwio/WioPay_flutter_SDK.git
      ref: v0.1.0
```

Then run `flutter pub get`. See [CHANGELOG.md](CHANGELOG.md) for what each version contains.

## Usage

```dart
import 'package:wio_pay_sdk/wio_pay_sdk.dart';

final wioPay = WioPayClient(
  config: WioPayConfig.localUat(), // Android emulator: http://10.0.2.2:3000/api/uat
  sessionProvider: MerchantServerSessionProvider(
    endpoint: Uri.parse('http://localhost:4100/wiopay/session'),
    headers: {'Authorization': 'Bearer <your app-user token>'},
  ),
);

final txn = await wioPay.createTransaction(CreateTransactionRequest(
  amountMinor: 15000, // AED 150.00
  currency: 'AED',
  orderId: 'order001',
  appUtr: 'merchantRef${DateTime.now().millisecondsSinceEpoch % 1000000000}',
  description: 'Demo payment',
  redirectUrl: Uri.parse('https://yoursite.com/return'),
  customer: const CustomerDetails(
    firstName: 'Ali', lastName: 'Test', email: 'ali@example.com',
    isdCode: '+971', mobileNumber: '501234567',
  ),
));

// Open txn.redirectUri (WebView or url_launcher) so the customer can pay, then:
final status = await wioPay.checkStatus(transactionUtr: txn.transactionUtr);
if (status.isPaid) { /* CAPTURED */ }
```

To use your own transport instead of `MerchantServerSessionProvider`, implement `WioPaySessionProvider`.

## Checkout (Android, iOS and web)

`openCheckout` works like Razorpay's checkout: one call creates the transaction and shows the Wio Pay Web View.

**Pass your redirect URL** in the request (`redirectUrl`). Wio Pay pushes the payment response there (`?status=…&transactionUtr=…`). Meanwhile the SDK watches for it and takes control back at that point, confirms the payment with Wio Pay, and hands the result to your app. The URL must be `https` (plain `http` only for localhost), with no query string or fragment. On web, use a page of your Flutter app (same origin), because that page calls `handleCheckoutReturn`. If you omit it, the SDK falls back to its own return URL.

| | Android / iOS | Web |
|---|---|---|
| Where the Wio Pay Web View opens | Full-screen in-app WebView | **The same browser tab** (no new tab or popup) |
| How you get the result | `await wioPay.openCheckout(...)` returns it | Call `await wioPay.handleCheckoutReturn()` when your app starts |

```dart
// Pay button (all platforms). request.redirectUrl = your return page,
// e.g. Uri.parse('https://shop.example.com/payment/return')
final result = await wioPay.openCheckout(context, request); // web: navigates away, never returns

// App start (web): result after the customer comes back, null otherwise
final returned = await wioPay.handleCheckoutReturn();

switch (result /* or returned */) {
  case WioPayCheckoutSuccess(:final status):  // CAPTURED, SETTLED or AUTHORIZED
  case WioPayCheckoutFailure(:final status):  // FAILED, DECLINED, CANCELLED, EXPIRED, ABORTED, REFUNDED
  case WioPayCheckoutCancelled():             // customer left the page (see confirmedNotCharged)
  case WioPayCheckoutPending():               // outcome unknown: verify again later
}
// Then ALWAYS verify on your server before showing success (see below).
```

How it works:

1. **Mobile:** the SDK opens the Wio Pay Web View in an in-app WebView and watches for your redirect URL (default if none: `https://return.wiopay-sdk.invalid/checkout`, which never resolves). When Wio Pay redirects there, the SDK stops the WebView from loading it, closes the WebView and returns the result. The WebView loads only `https` pages (including the card issuer's 3-D Secure pages) and blocks `javascript:`, `data:`, `file:`, `intent:` and other schemes. While it's open the SDK checks the status every 2 s and closes the page on a final status, or at once when the customer taps "back to store".
2. **Web:** Wio Pay returns the tab to your redirect URL (default if none: the current page, without query or fragment). The SDK saves the pending payment in `sessionStorage`, and sends the tab to the Wio Pay Web View. When Wio Pay sends the customer back, `handleCheckoutReturn` confirms the saved payment with the status API, removes Wio Pay's parameters from the address bar, and returns the result. It ignores the `status` in the URL, and if the URL names a different transaction it still checks the tab's own payment. The browser Back button counts as leaving the page.
3. The outcome always comes from Wio Pay's status API, never from the page or a URL.

**Results**

| Result | Statuses / cause | Safe to tell the customer (after your server verifies) |
|---|---|---|
| `WioPayCheckoutSuccess` | `CAPTURED`, `SETTLED`, `AUTHORIZED` | "Payment successful" |
| `WioPayCheckoutFailure` | `FAILED`, `DECLINED`, `CANCELLED`, `EXPIRED`, `ABORTED`, `REFUNDED`; reason in `status.responseMessage` | "Payment failed, no money taken" + retry |
| `WioPayCheckoutCancelled` | Customer left the page before a final status | "Cancelled"; add "not charged" only if `confirmedNotCharged` (status `CREATED`) |
| `WioPayCheckoutPending` | Still `PROCESSING`, status call failed (`error`), or timed out | "Confirming your payment, please don't pay again" |

Temporary errors (network, timeout, 5xx, 429) are retried. A permanent error (other 4xx) stops the checks and is returned in `WioPayCheckoutPending.error`. On mobile, if no final status arrives within `timeout` (15 min), the page closes and you get `Pending`.

Options: `WioPayCheckoutOptions(title:, confirmCancel:, livePollInterval:, statusPollAttempts:, statusPollInterval:, timeout:)`.

## Verify every payment on your server (required)

The SDK result comes from the customer's device, which can be modified. As soon as you receive it, send `appUtr` and `transactionUtr` (never the amount) to your server. The server asks Wio Pay directly and compares the answer with **its own** order record. Show success and fulfil only when it says verified.

1. **Before checkout**, record the order on your server: `appUtr`, amount and currency, priced by the server.
2. **After the SDK returns**, call your verify endpoint for every result.
3. **The server checks:** status `CAPTURED`/`SETTLED`; `transactionUtr`, `appUtr`, amount and currency match the order; the order belongs to the signed-in customer; mark paid once per `transactionUtr`.

The reference server implements this as `POST /orders` and `POST /wiopay/verify` ([example/merchant_server/server.js](example/merchant_server/server.js)); the sample app calls it from [lib/merchant_api.dart](example/store_app/lib/merchant_api.dart) and shows "Payment successful" only after verification.

Platform requirements: Android `minSdk` 21 or later; iOS 15 or later (Xcode 27 builds only target iOS 15+). On iOS 27 your app must use the UIScene lifecycle (see `example/store_app/ios/Runner/AppDelegate.swift` and `Info.plist`), or it will not launch. 

For a complete integration (a store, checkout, hosted payment page and status polling), see the sample app in [example/store_app](example/store_app/README.md).

### Errors

Every error is a `WioPayException`. The subtypes are:

- `WioPayValidationException`: invalid input, rejected before anything is sent.
- `WioPaySessionException`: the merchant server failed or returned a bad session.
- `WioPayApiException`: Wio Pay returned a non-2xx status. It carries `statusCode` and the decoded `body`.
- `WioPayNetworkException`: a timeout, a network failure or a response that isn't JSON.

Error messages, `WioPaySession.toString()` and `CustomerDetails.toString()` never include the token or customer PII.
