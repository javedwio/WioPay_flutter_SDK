import '../errors.dart';

enum TransactionType { purchase, auth }

enum RefundType { partial, full }

class BillingAddress {
  const BillingAddress({
    required this.addressLine1,
    required this.addressLine2,
    required this.city,
    required this.countryCode,
    this.addressLine3,
    this.state,
    this.pinCode,
    this.isShippingAddressSame = true,
  });

  final String addressLine1;

  /// Mandatory for Wio Pay ("AddressLine2 is mandatory in billing address").
  final String addressLine2;
  final String? addressLine3;
  final String city;
  final String? state;
  final String countryCode;
  final String? pinCode;
  final bool isShippingAddressSame;

  Map<String, dynamic> toJson() => _compact({
        'addressLine1': addressLine1,
        'addressLine2': addressLine2,
        'addressLine3': addressLine3,
        'city': city,
        'state': state,
        'countryCode': countryCode,
        'pinCode': pinCode,
        'isShippingAddressSame': isShippingAddressSame,
      });
}

class CustomerDetails {
  const CustomerDetails({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.isdCode,
    required this.mobileNumber,
    this.billingAddress,
  });

  final String firstName;
  final String lastName;
  final String email;
  final String isdCode;
  final String mobileNumber;
  final BillingAddress? billingAddress;

  Map<String, dynamic> toJson() => _compact({
        'firstName': firstName,
        'lastName': lastName,
        'email': email,
        'isdCode': isdCode,
        'mobileNumber': mobileNumber,
        'billingAddress': billingAddress?.toJson(),
      });

  // PII stays out of logs.
  @override
  String toString() => 'CustomerDetails(<redacted>)';
}

/// Body of `POST /checkout/apis/v2/transactions` (hosted checkout).
class CreateTransactionRequest {
  const CreateTransactionRequest({
    required this.amountMinor,
    required this.currency,
    required this.orderId,
    required this.appUtr,
    required this.description,
    required this.customer,
    this.transactionType = TransactionType.purchase,
    this.paymentMethod = 'CARD',
    this.redirectUrl,
    this.webhookUrl,
    this.webhookEvents = const [],
    this.refundType = RefundType.partial,
    this.refundMinAmountMinor = 100,
  });

  /// Amount in the smallest currency unit (AED 150.00 → 15000).
  final int amountMinor;
  final String currency;

  /// Alphanumeric, max 18 chars.
  final String orderId;

  /// Your unique reference for this transaction, 5–25 chars. Also usable to
  /// look the transaction up in [WioPayClient.checkStatus].
  final String appUtr;
  final String description;
  final CustomerDetails customer;
  final TransactionType transactionType;
  final String paymentMethod;

  /// Your return URL: where Wio Pay pushes the response after payment, as
  /// `?status=…&transactionUtr=…`. With `openCheckout`, the SDK takes control
  /// back at this URL (mobile: intercepted inside the WebView, never loaded;
  /// web: the page that calls `handleCheckoutReturn`) and hands your app the
  /// confirmed result. Must be `https` (http only for localhost), with no
  /// query string or fragment.
  final Uri? redirectUrl;
  final Uri? webhookUrl;
  final List<String> webhookEvents;
  final RefundType refundType;
  final int refundMinAmountMinor;

  static final _orderIdPattern = RegExp(r'^[A-Za-z0-9]{1,18}$');

  /// Copy with a different [redirectUrl]. Used by the in-app checkout, which
  /// supplies its own return URL.
  CreateTransactionRequest copyWith({Uri? redirectUrl}) =>
      CreateTransactionRequest(
        amountMinor: amountMinor,
        currency: currency,
        orderId: orderId,
        appUtr: appUtr,
        description: description,
        customer: customer,
        transactionType: transactionType,
        paymentMethod: paymentMethod,
        redirectUrl: redirectUrl ?? this.redirectUrl,
        webhookUrl: webhookUrl,
        webhookEvents: webhookEvents,
        refundType: refundType,
        refundMinAmountMinor: refundMinAmountMinor,
      );

  void validate() {
    if (amountMinor <= 0) {
      throw const WioPayValidationException('amountMinor must be > 0');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const WioPayValidationException('currency must be an ISO-4217 code');
    }
    if (!_orderIdPattern.hasMatch(orderId)) {
      throw const WioPayValidationException(
          'orderId must be 1–18 alphanumeric characters');
    }
    if (appUtr.length < 5 || appUtr.length > 25) {
      throw const WioPayValidationException('appUtr must be 5–25 characters');
    }
    if (description.trim().isEmpty) {
      throw const WioPayValidationException('description is required');
    }
    final address = customer.billingAddress;
    if (address != null &&
        (address.addressLine1.trim().isEmpty ||
            address.addressLine2.trim().isEmpty)) {
      throw const WioPayValidationException(
          'billingAddress.addressLine1 and addressLine2 are required');
    }
    if (redirectUrl != null && redirectUrl!.hasQuery) {
      // Wio Pay appends "?status=...&transactionUtr=..." unconditionally,
      // which would corrupt an existing query string.
      throw const WioPayValidationException(
          'redirectUrl must not contain a query string');
    }
  }

  Map<String, dynamic> toJson() => {
        'amount': amountMinor.toString(),
        'currency': currency,
        'description': description,
        'transactionType': transactionType.name.toUpperCase(),
        'orderId': orderId,
        'paymentMethod': paymentMethod,
        'app': _compact({
          'appUtr': appUtr,
          'redirectUrl': redirectUrl?.toString(),
          if (webhookUrl != null) 'webhook': webhookUrl.toString(),
          if (webhookUrl != null) 'events': webhookEvents,
        }),
        'refundConfig': {
          'type': refundType.name.toUpperCase(),
          'minAmount': refundMinAmountMinor.toString(),
        },
        'customerDetails': customer.toJson(),
      };
}

Map<String, dynamic> _compact(Map<String, dynamic> m) =>
    Map.of(m)..removeWhere((_, v) => v == null);
