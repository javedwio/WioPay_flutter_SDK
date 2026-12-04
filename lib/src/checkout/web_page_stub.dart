// Non-web builds: the web checkout is never used there.

Never _webOnly() => throw UnsupportedError('Only available on web');

/// The page's current URL.
Uri currentPageUrl() => _webOnly();

/// Sends this tab to [url] (same tab, no popup).
void navigatePageTo(Uri url) => _webOnly();

/// Replaces the address bar URL without reloading or adding history.
void replacePageUrl(Uri url) => _webOnly();

/// Session storage (per tab). Returns null when unavailable.
String? readSession(String key) => _webOnly();
void writeSession(String key, String value) => _webOnly();
void removeSession(String key) => _webOnly();
