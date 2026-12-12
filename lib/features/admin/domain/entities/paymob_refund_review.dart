import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';

/// Why a captured Paymob payment landed in the manual refund queue
/// (migration 098 §10 `paymob_refund_reviews.reason`).
abstract final class PaymobRefundReason {
  static const paidAfterExpiry = 'paid_after_expiry';
  static const amountMismatch = 'amount_mismatch';
  static const currencyMismatch = 'currency_mismatch';
}

/// Display length of the short order handle shown in review rows.
const paymobRefundShortOrderIdLength = 8;

/// First [paymobRefundShortOrderIdLength] characters of [id], unchanged
/// when the id is already short.
String shortPaymobRefundOrderId(String id) =>
    id.length <= paymobRefundShortOrderIdLength
        ? id
        : id.substring(0, paymobRefundShortOrderIdLength);

/// One captured payment awaiting a manual refund decision.
///
/// Mirrors one row of `public.paymob_refund_reviews` (migration 098):
/// a Paymob success that arrived after its order expired (or with a
/// mismatched amount/currency). The money was captured by the provider
/// but the order was never marked paid — an admin refunds manually and
/// records the outcome here, which closes the order's refund flag in
/// the same transaction (corrections to AUD-004).
final class PaymobRefundReview extends Equatable {
  const PaymobRefundReview({
    required this.id,
    required this.paymobTxnId,
    required this.amount,
    required this.currency,
    required this.reason,
    required this.createdAt,
    this.paymobOrderId,
    this.paymentId,
    this.orderId,
  });

  /// `paymob_refund_reviews.id` — the value the review RPC acts on.
  final String id;

  /// Provider transaction id (`paymob_txn_id`, unique in the queue).
  final String paymobTxnId;

  /// Provider order id (`paymob_order_id`), when the callback carried one.
  final String? paymobOrderId;

  /// Matched `payments.id` behind the capture; null only when the
  /// payment row is gone (the queue FK is ON DELETE SET NULL).
  final String? paymentId;

  /// `orders.id` the capture belongs to; null when that order row was
  /// deleted after queueing (ON DELETE SET NULL) — the review can
  /// still be recorded, there is just no order left to open.
  final String? orderId;

  /// Captured amount in integer minor units, exactly as reported.
  final Money amount;

  /// Currency the provider reported (ISO code, e.g. `EGP`).
  final String currency;

  /// One of [PaymobRefundReason].
  final String reason;

  /// When the capture was queued (server timestamp).
  final DateTime createdAt;

  /// Short order handle for the row header; empty without an order.
  String get shortOrderId =>
      orderId == null ? '' : shortPaymobRefundOrderId(orderId!);

  @override
  List<Object?> get props => [
        id,
        paymobTxnId,
        paymobOrderId,
        paymentId,
        orderId,
        amount,
        currency,
        reason,
        createdAt,
      ];
}
