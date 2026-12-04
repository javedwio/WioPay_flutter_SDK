# Changelog

## 0.1.0

First release for merchant integration.

- `WioPayClient` with `createTransaction` and `checkStatus` for Wio Pay hosted checkout (`/checkout/apis/v2/transactions`).
- Credentials stay on the merchant server. The app gets a short-lived session from `POST /wiopay/session` through `MerchantServerSessionProvider`. The session is cached and refreshed once on a 401.
- In-app checkout on Android and iOS (WebView with close button, return-URL detection and automatic close after payment). Same-tab redirect on the web, with the result read from the return URL.
- Typed checkout results, input validation before any network call, and errors that never include the token.
- Example store app (web, Android, iOS), a reference merchant server, and `example/run_ios.sh` for testing on an iOS simulator.
