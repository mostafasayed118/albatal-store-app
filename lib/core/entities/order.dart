import 'package:equatable/equatable.dart';

import 'address.dart';
import 'money.dart';
import 'product.dart';

/// Status of a placed order. Maps to the orders page tabs:
/// - [pending] / [placed] / [processing] / [shipped] → "Active" tab
/// - [delivered] → "Completed" tab
/// - [cancelled] → "Cancelled" tab
///
/// [pending] = created but not yet paid (server-side checkout flow).
/// [paid] = payment confirmed by webhook (transitions to [placed] or
/// [processing] for fulfillment).
/// [expired] = pending order whose payment window lapsed (server-side
/// expiry cron). Terminal: shown under cancelled.
enum OrderStatus {
  pending,
  placed,
  paid,
  processing,
  shipped,
  delivered,
  cancelled,
  refunded,
  expired;

  /// Parses the server's status string into the enum, degrading to
  /// [OrderStatus.pending] for null or unknown values — the same
  /// fail-soft contract as [AdminOrderStatus.fromName] on the admin
  /// side, so a typo or a new server value can never break checkout
  /// (audit 2026-09-21: no raw `== 'pending'` on strings).
  static OrderStatus fromName(String? raw) => OrderStatus.values
      .firstWhere((s) => s.name == raw, orElse: () => OrderStatus.pending);
}

/// An immutable snapshot of a successfully placed order.
///
/// The [items], [address], and money fields are copies taken at placement time,
/// so a later change to the catalog or address book never rewrites history.
final class Order extends Equatable {
  const Order({
    required this.id,
    required this.items,
    required this.subtotal,
    required this.shipping,
    required this.total,
    required this.status,
    required this.placedAt,
    required this.paymentMethod,
    this.address,
    this.carrier,
    this.trackingNumber,
    this.refundNeeded = false,
    this.cancelledAt,
  });

  final String id;
  final List<CartItem> items;
  final Money subtotal;
  final Money shipping;
  final Money total;
  final OrderStatus status;
  final DateTime placedAt;
  final String paymentMethod;
  final Address? address;

  /// Carrier / tracking number set by an admin when the order ships.
  final String? carrier;
  final String? trackingNumber;

  /// A paid order was cancelled and needs an out-of-band refund. No
  /// provider refund is initiated by the app.
  final bool refundNeeded;

  /// Set by the server when a customer cancellation succeeds.
  final DateTime? cancelledAt;

  int get itemCount => items.fold(0, (v, i) => v + i.quantity);

  Order copyWith({
    OrderStatus? status,
    Address? address,
    String? carrier,
    String? trackingNumber,
    bool? refundNeeded,
    DateTime? cancelledAt,
  }) =>
      Order(
        id: id,
        items: items,
        subtotal: subtotal,
        shipping: shipping,
        total: total,
        status: status ?? this.status,
        placedAt: placedAt,
        paymentMethod: paymentMethod,
        address: address ?? this.address,
        carrier: carrier ?? this.carrier,
        trackingNumber: trackingNumber ?? this.trackingNumber,
        refundNeeded: refundNeeded ?? this.refundNeeded,
        cancelledAt: cancelledAt ?? this.cancelledAt,
      );

  @override
  List<Object?> get props => [
        id,
        items,
        subtotal,
        shipping,
        total,
        status,
        placedAt,
        paymentMethod,
        address,
        carrier,
        trackingNumber,
        refundNeeded,
        cancelledAt,
      ];
}
