import 'dart:convert';

import 'checkout_page.dart' show CheckoutExit;

/// Session-storage key for the checkout the tab left for.
const pendingCheckoutKey = 'wiopay.pendingCheckout';

/// The payment this tab was sent off to pay, saved before leaving.
class PendingWebCheckout {
  const PendingWebCheckout({
    required this.transactionUtr,
    required this.appUtr,
    required this.paymentUrl,
    required this.createdAt,
  });

  final String transactionUtr;
  final String appUtr;
  final Uri paymentUrl;
  final DateTime createdAt;

  String encode() => jsonEncode({
        'transactionUtr': transactionUtr,
        'appUtr': appUtr,
        'paymentUrl': paymentUrl.toString(),
        'createdAt': createdAt.toUtc().toIso8601String(),
      });

  /// Null for missing or malformed data.
  static PendingWebCheckout? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map<String, dynamic>) return null;
      final utr = m['transactionUtr'], app = m['appUtr'], url = m['paymentUrl'], at = m['createdAt'];
      if (utr is! String || !isValidTransactionUtr(utr) || app is! String || url is! String || at is! String) {
        return null;
      }
      final created = DateTime.tryParse(at);
      final payUrl = Uri.tryParse(url);
      if (created == null || payUrl == null) return null;
      return PendingWebCheckout(transactionUtr: utr, appUtr: app, paymentUrl: payUrl, createdAt: created);
    } on FormatException {
      return null;
    }
  }
}

final _utrPattern = RegExp(r'^[A-Za-z0-9_]{5,64}$');

bool isValidTransactionUtr(String v) => _utrPattern.hasMatch(v);

const _returnParams = {'status', 'transactionUtr', 'appUtr'};

/// Reads the references Wio Pay appends to the return URL. Wio Pay always
/// adds `?…`, so a URL that already had a query gets a second `?`; values are
/// cut at it. The `status` parameter is ignored on purpose: anyone can edit
/// it, so the outcome always comes from the status API.
({String? transactionUtr, String? appUtr}) parseReturnParams(Uri url) {
  String? clean(String? v) {
    final s = v?.split('?').first.trim();
    return s == null || s.isEmpty ? null : s;
  }

  final q = url.queryParameters;
  final utr = clean(q['transactionUtr']);
  return (
    transactionUtr: utr != null && isValidTransactionUtr(utr) ? utr : null,
    appUtr: clean(q['appUtr']),
  );
}

/// [url] without the parameters Wio Pay appended, so a refresh does not
/// re-run the return. Other parameters and the fragment are kept.
Uri cleanReturnUrl(Uri url) {
  if (!url.queryParameters.keys.any(_returnParams.contains)) return url;
  final kept = Map.of(url.queryParameters)..removeWhere((k, _) => _returnParams.contains(k));
  final cleaned = Uri(
    scheme: url.scheme,
    host: url.host,
    port: url.hasPort ? url.port : null,
    path: url.path,
    queryParameters: kept.isEmpty ? null : kept,
    fragment: url.hasFragment ? url.fragment : null,
  );
  return cleaned;
}

/// The URL Wio Pay should send the tab back to: this page, without query or
/// fragment (Wio Pay appends its own query).
Uri webReturnUrlFor(Uri page) => Uri(
      scheme: page.scheme,
      host: page.host,
      port: page.hasPort ? page.port : null,
      path: page.path.isEmpty ? '/' : page.path,
    );

/// What to confirm when the page loads, or null when this load is not a
/// return from checkout.
///
/// The saved record wins over the URL: if the URL names a different
/// transaction (edited, or stale), the tab's own payment is checked.
({String transactionUtr, String appUtr, CheckoutExit exit})? decideWebReturn({
  required Uri url,
  required PendingWebCheckout? stored,
  required DateTime now,
  Duration maxAge = const Duration(hours: 1),
}) {
  final fresh = stored != null && now.difference(stored.createdAt) <= maxAge ? stored : null;
  final params = parseReturnParams(url);

  if (fresh != null) {
    // Back from Wio Pay with references → returned. Back button → closed.
    final exit = params.transactionUtr != null ? CheckoutExit.returned : CheckoutExit.closed;
    return (transactionUtr: fresh.transactionUtr, appUtr: fresh.appUtr, exit: exit);
  }
  if (params.transactionUtr != null) {
    // No saved record (storage blocked, or another tab): confirm by reference.
    return (transactionUtr: params.transactionUtr!, appUtr: params.appUtr ?? '', exit: CheckoutExit.returned);
  }
  return null;
}
