import 'package:web/web.dart' as web;

Uri currentPageUrl() => Uri.parse(web.window.location.href);

/// Only `https` pages (the Wio Pay Web View) are opened.
void navigatePageTo(Uri url) {
  if (url.scheme != 'https') {
    throw ArgumentError.value(url.scheme, 'url', 'Only https payment pages are opened');
  }
  web.window.location.assign(url.toString());
}

void replacePageUrl(Uri url) => web.window.history.replaceState(null, '', url.toString());

// sessionStorage can throw (private mode, blocked storage): treat as empty.
String? readSession(String key) {
  try {
    return web.window.sessionStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

void writeSession(String key, String value) {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (_) {}
}

void removeSession(String key) {
  try {
    web.window.sessionStorage.removeItem(key);
  } catch (_) {}
}
