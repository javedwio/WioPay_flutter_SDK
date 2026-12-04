# Wio Store: sample app for `wio_pay_sdk`

A Flutter version of the `localhost:4000/checkout.html` demo store that uses the SDK. It runs on web, Android and iOS.

| Screen | What it does | SDK call |
|---|---|---|
| Store | Product grid and cart | none |
| Checkout | Customer details, shipping address, order summary and a **Pay with Wio Pay** button | `wioPay.createTransaction(...)`, then opens `redirectUri` |
| Payment | Polls every 5 s until the payment succeeds or fails, and shows the result | `wioPay.checkStatus(...)` |

The app has **no merchant credentials**. `lib/config.dart` points the SDK at the merchant server, which returns a short-lived session.

## Run it

The app needs three processes:

```bash
# 1. Wio Pay proxy (already used by the API playground)
cd ~/files_Testing && node proxy.js                       # :3000

# 2. Merchant server: the only place credentials live
cd ~/wio_pay_flutter_sdk/example/merchant_server
node --env-file=.env server.js                            # :4100
# .env (chmod 600, git-ignored) holds WIOPAY_USERNAME / WIOPAY_API_KEY

# 3. The app
cd ~/wio_pay_flutter_sdk/example/store_app
fvm spawn 3.38.5 run -d web-server --web-port 5050 --web-hostname 127.0.0.1   # then open http://localhost:5050
```

Bind to `127.0.0.1`: with `--web-hostname localhost` the dev server may listen on IPv6 only, and browsers using IPv4 then cannot connect. Open the app as `http://localhost:5050`, because that is the origin the merchant server allows.

On **web**, the payment page opens in the same tab. Wio Pay then redirects back to `http://localhost:5050/?appUtr=…`, and the app opens straight on the status screen.

On **mobile**, the payment page opens in the browser. When you come back to the app, the status screen checks again. You can also tap **Check status now**.

### Android emulator

Inside the emulator, `localhost` refers to the emulator itself, so pass the host machine's address instead:

```bash
fvm spawn 3.38.5 run -d emulator-5554 \
  --dart-define=WIOPAY_BASE_URL=http://10.0.2.2:3000/api/uat \
  --dart-define=MERCHANT_SERVER_URL=http://10.0.2.2:4100
```

Plain `http://` is allowed in debug builds only (`android/app/src/debug/AndroidManifest.xml`, plus `NSAllowsLocalNetworking` on iOS).
