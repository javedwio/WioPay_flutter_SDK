# Testing the in-app checkout on an iOS simulator

This runs the Wio Store sample app on an iPhone simulator against Wio Pay UAT. Checkout opens the payment page in an in-app WebView. When payment finishes, the SDK closes the page and the app shows the result.

## 1. One-time setup (about 5 minutes, plus the simulator download if needed)

| Need | Check | Install |
|---|---|---|
| Xcode 16+ (license accepted; Xcode 27 also works) | `xcodebuild -version` | `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch` |
| iOS simulator runtime | `xcrun simctl list devices available \| grep iPhone` | `xcodebuild -downloadPlatform iOS` |
| Flutter 3.38.5+ (or fvm) | `flutter --version` | https://docs.flutter.dev/get-started/install/macos |
| CocoaPods | `pod --version` | `brew install cocoapods` |
| Node.js 20+ | `node --version` | `brew install node` |

## 2. Add the UAT credentials

You'll get these separately. They are not in this zip.

```bash
cd wio_pay_flutter_sdk/example
cp merchant_server/.env.example merchant_server/.env
# edit merchant_server/.env: set WIOPAY_USERNAME and WIOPAY_API_KEY
```

## 3. Run

```bash
cd wio_pay_flutter_sdk/example
./run_ios.sh
```

The script:

1. Checks the tools above.
2. Starts the merchant server on `127.0.0.1:4100`. Only this Mac can reach it.
3. Confirms the server can get a Wio Pay token.
4. Boots an iPhone simulator and builds and launches the app.

The first build takes 3–5 minutes. Press `q` in the terminal or Ctrl+C to stop everything.

## 4. What to test

1. **Add to cart** → **Checkout** → **Pay with Wio Pay**.
2. The Pine Labs payment page opens inside the app, under a "Wio Pay checkout" bar with a close (X) button.
3. Pay with a UAT test card.
   - **Expected:** within about 3 s of paying, the page closes by itself (no "back to store" tap) and the app shows **Payment successful**.
4. Start another payment and tap **X**, then **Cancel payment**.
   - **Expected:** the app stays on checkout with "Payment cancelled. You have not been charged."
5. Optional: pay with a card that will be declined.
   - **Expected:** **Payment failed**.

Please report any step where the page does not close by itself after paying. That is the key thing to verify.

## Troubleshooting

| Problem | Fix |
|---|---|
| `Merchant server could not get a Wio Pay token` | Check `.env` and access to `bureaumeauat-acq-apigw.creditpluspinelabs.com`; see `merchant_server/server.log` |
| `Port 4100 is already in use` | `lsof -iTCP:4100 -sTCP:LISTEN`, then stop that process |
| CocoaPods or signing errors on build | `cd store_app/ios && pod install`, then re-run; simulators need no signing |
| No iPhone simulator | `xcodebuild -downloadPlatform iOS`, or add one in Xcode → Settings → Platforms |
