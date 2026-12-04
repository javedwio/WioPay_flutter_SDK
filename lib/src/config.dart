/// Where the SDK sends Wio Pay API calls.
class WioPayConfig {
  const WioPayConfig({
    required this.baseUrl,
    this.timeout = const Duration(seconds: 30),
  });

  /// Local proxy (`node proxy.js`) forwarding to the UAT gateway.
  ///
  /// On an Android emulator use `http://10.0.2.2:3000/api/uat` instead, since
  /// `localhost` there is the emulator itself.
  factory WioPayConfig.localUat() =>
      WioPayConfig(baseUrl: Uri.parse('http://localhost:3000/api/uat'));

  /// Base URL that `/checkout/apis/v2/...` paths are appended to.
  final Uri baseUrl;

  /// Per-request timeout.
  final Duration timeout;

  Uri resolve(String path, [Map<String, String>? query]) {
    final base = baseUrl.toString().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base$path');
    return query == null || query.isEmpty
        ? uri
        : uri.replace(queryParameters: query);
  }
}
