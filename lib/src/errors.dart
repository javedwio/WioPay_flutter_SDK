/// Base type for every error the SDK throws.
sealed class WioPayException implements Exception {
  const WioPayException(this.message);

  final String message;

  /// True when trying the same call again later may succeed (network blip,
  /// timeout, 5xx, rate limit). False for errors that will repeat, such as
  /// a 400 or 403, or invalid input.
  bool get isRetryable;

  @override
  String toString() => '$runtimeType: $message';
}

bool _retryableStatus(int? code) =>
    code == null || code == 408 || code == 429 || code >= 500;

/// The merchant server did not return a usable session.
class WioPaySessionException extends WioPayException {
  const WioPaySessionException(super.message, {this.statusCode});

  final int? statusCode;

  @override
  bool get isRetryable => _retryableStatus(statusCode);
}

/// Wio Pay returned a non-2xx response.
///
/// [body] is the decoded response body (never the request, so customer data
/// and the bearer token are not carried in the error).
class WioPayApiException extends WioPayException {
  const WioPayApiException(super.message, {required this.statusCode, this.body});

  final int statusCode;
  final Map<String, dynamic>? body;

  @override
  bool get isRetryable => _retryableStatus(statusCode);

  @override
  String toString() => 'WioPayApiException($statusCode): $message';
}

/// Network failure, timeout or unparsable response.
class WioPayNetworkException extends WioPayException {
  const WioPayNetworkException(super.message);

  @override
  bool get isRetryable => true;
}

/// Request rejected locally before being sent.
class WioPayValidationException extends WioPayException {
  const WioPayValidationException(super.message);

  @override
  bool get isRetryable => false;
}
