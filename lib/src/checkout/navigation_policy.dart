/// Default return URL when the merchant gives no `redirectUrl` (mobile).
///
/// `.invalid` is a reserved TLD (RFC 2606) that never resolves, so if the
/// WebView ever failed to intercept it the page would not load anywhere.
final Uri checkoutReturnUrl =
    Uri.parse('https://return.wiopay-sdk.invalid/checkout');

enum CheckoutNavigation {
  /// Load the page (payment page, 3-D Secure / bank pages).
  allow,

  /// Do not load it.
  block,

  /// Wio Pay is pushing the response to the return URL: stop loading, close
  /// the WebView and confirm the status.
  returned,
}

String _normPath(String p) => p.isEmpty ? '/' : p;

/// True when [url] is the return URL [target] (same scheme, host, port and
/// path; Wio Pay's appended query is ignored). Hosts compare case-insensitively.
bool isReturnUrl(Uri url, Uri target) =>
    url.scheme.toLowerCase() == target.scheme.toLowerCase() &&
    url.host.toLowerCase() == target.host.toLowerCase() &&
    url.port == target.port &&
    _normPath(url.path) == _normPath(target.path);

/// Decides what the checkout WebView does with a navigation to [url].
///
/// * The return URL (the merchant's `redirectUrl`, or the SDK default) in any
///   frame → [CheckoutNavigation.returned]. It is never loaded.
/// * `https` → allowed (the Wio Pay Web View and the card issuer's 3-D Secure
///   pages live on different hosts, so hosts are not restricted).
/// * `about:` in a sub-frame (blank/srcdoc iframes) → allowed.
/// * Anything else (`http`, `javascript:`, `data:`, `file:`, `intent:`,
///   custom app schemes) → blocked.
CheckoutNavigation decideCheckoutNavigation(
  Uri url, {
  required bool isMainFrame,
  Uri? returnUrl,
}) {
  if (isReturnUrl(url, returnUrl ?? checkoutReturnUrl)) return CheckoutNavigation.returned;
  final scheme = url.scheme.toLowerCase();
  if (scheme == 'https') return CheckoutNavigation.allow;
  if (!isMainFrame && scheme == 'about') return CheckoutNavigation.allow;
  return CheckoutNavigation.block;
}

const _devHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

/// Problem with a merchant `redirectUrl`, or null when it is usable:
/// `https` (plain `http` only for local development hosts), no query string
/// (Wio Pay appends `?status=…&transactionUtr=…`) and no fragment.
String? redirectUrlProblem(Uri url) {
  final scheme = url.scheme.toLowerCase();
  if (url.host.isEmpty) return 'redirectUrl must be an absolute URL';
  if (scheme != 'https' && !(scheme == 'http' && _devHosts.contains(url.host.toLowerCase()))) {
    return 'redirectUrl must use https (http only for localhost)';
  }
  if (url.hasQuery) return 'redirectUrl must not contain a query string';
  if (url.hasFragment) return 'redirectUrl must not contain a #fragment';
  return null;
}
