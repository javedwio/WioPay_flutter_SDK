/// Response of `POST /checkout/apis/v2/transactions`.
///
/// Open [redirectUri] (WebView or browser) to let the customer pay, then call
/// [WioPayClient.checkStatus] with [transactionUtr].
class CreateTransactionResponse {
  const CreateTransactionResponse({
    required this.transactionUtr,
    required this.redirectUri,
    required this.responseStatus,
    this.responseMessage,
    this.orderId,
    this.appUtr,
    this.amountMinor,
    this.expiresIn,
    this.timeUnit,
    this.timestamp,
    this.raw = const {},
  });

  factory CreateTransactionResponse.fromJson(Map<String, dynamic> json) =>
      CreateTransactionResponse(
        transactionUtr: json['transactionUtr'] as String? ?? '',
        redirectUri: Uri.tryParse(json['redirectUri'] as String? ?? ''),
        responseStatus: json['responseStatus'] as String? ?? '',
        responseMessage: json['responseMessage'] as String?,
        orderId: json['orderId'] as String?,
        appUtr: json['appUtr'] as String?,
        amountMinor: int.tryParse('${json['amount']}'),
        expiresIn: json['expiresIn'] as int?,
        timeUnit: json['timeUnit'] as String?,
        timestamp: json['timestamp'] as String?,
        raw: json,
      );

  /// e.g. `txn_17867010705860PW88Q8`.
  final String transactionUtr;

  /// Hosted checkout page for the customer.
  final Uri? redirectUri;

  /// `CREATED` on success.
  final String responseStatus;
  final String? responseMessage;
  final String? orderId;
  final String? appUtr;
  final int? amountMinor;

  /// Lifetime of [redirectUri], in [timeUnit] (e.g. 59 MINUTES).
  final int? expiresIn;
  final String? timeUnit;
  final String? timestamp;

  /// Full decoded response, for fields not modelled above.
  final Map<String, dynamic> raw;
}
