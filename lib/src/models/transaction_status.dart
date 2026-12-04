/// Response of `GET /checkout/apis/v2/transactions`.
class TransactionStatus {
  const TransactionStatus({
    required this.transactionUtr,
    required this.responseStatus,
    this.responseMessage,
    this.orderId,
    this.appUtr,
    this.amountMinor,
    this.currency,
    this.transactionType,
    this.paymentMode,
    this.attemptCount,
    this.maskedCardNumber,
    this.cardScheme,
    this.timestamp,
    this.raw = const {},
  });

  factory TransactionStatus.fromJson(Map<String, dynamic> json) {
    final instrument = json['instrumentDetails'];
    return TransactionStatus(
      transactionUtr: json['transactionUtr'] as String? ?? '',
      responseStatus: json['responseStatus'] as String? ?? '',
      responseMessage: json['responseMessage'] as String?,
      orderId: json['orderId'] as String?,
      appUtr: json['appUtr'] as String?,
      amountMinor: int.tryParse('${json['amount']}'),
      currency: json['currency'] as String?,
      transactionType: json['transactionType'] as String?,
      paymentMode: json['paymentMode'] as String?,
      attemptCount: json['attemptCount'] as int?,
      maskedCardNumber:
          instrument is Map ? instrument['number'] as String? : null,
      cardScheme: instrument is Map ? instrument['scheme'] as String? : null,
      timestamp: json['timestamp'] as String?,
      raw: json,
    );
  }

  final String transactionUtr;

  /// e.g. CREATED, PROCESSING, AUTHORIZED, CAPTURED, SETTLED, FAILED,
  /// DECLINED, CANCELLED, EXPIRED, ABORTED, REFUNDED.
  final String responseStatus;
  final String? responseMessage;
  final String? orderId;
  final String? appUtr;
  final int? amountMinor;
  final String? currency;
  final String? transactionType;
  final String? paymentMode;
  final int? attemptCount;

  /// Already masked by Wio Pay, e.g. `512345******2346`.
  final String? maskedCardNumber;
  final String? cardScheme;
  final String? timestamp;

  /// Full decoded response, for fields not modelled above.
  final Map<String, dynamic> raw;

  String get _code => responseStatus.trim().toUpperCase();

  static const _paid = {'CAPTURED', 'SETTLED'};
  static const _failed = {'FAILED', 'DECLINED', 'CANCELLED', 'EXPIRED', 'ABORTED'};
  static const _refunded = {'REFUNDED'};

  /// Money has been taken: captured now, or settled later in the day.
  bool get isPaid => _paid.contains(_code);

  /// AUTH transaction approved, awaiting capture.
  bool get isAuthorized => _code == 'AUTHORIZED';

  /// Final failure: no money taken.
  bool get isFailed => _failed.contains(_code);

  /// Paid earlier, then refunded.
  bool get isRefunded => _refunded.contains(_code);

  /// Wio Pay will not change this status any more during checkout.
  bool get isFinal => isPaid || isAuthorized || isFailed || isRefunded;

  /// No final outcome yet (e.g. CREATED, PROCESSING) — poll again later.
  bool get isPending => !isFinal;
}
