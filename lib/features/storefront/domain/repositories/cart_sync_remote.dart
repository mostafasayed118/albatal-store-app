import 'package:equatable/equatable.dart';

/// Server half of cart sync (migration 095).
///
/// A cart line on the wire is product-based (the client cart is a
/// product + color + length + sample line, not a variant id), so the
/// port carries a small DTO instead of the presentation [CartItem] —
/// the repository decorator resolves products on pull and flattens on
/// push. Throws on transport/auth failure; the decorator decides the
/// fallback (local cart), never this port.
abstract interface class CartSyncRemote {
  /// Pulls the signed-in customer's cart lines.
  Future<List<CartSyncLine>> pullCart();

  /// Replaces the signed-in customer's product-based cart lines.
  Future<void> pushCart(List<CartSyncLine> lines);
}

/// One product-based cart line on the wire.
final class CartSyncLine extends Equatable {
  const CartSyncLine({
    required this.productId,
    required this.color,
    required this.length,
    required this.quantity,
    this.sample = false,
  });

  final String productId;

  /// Empty when the product is a one-size / sample line.
  final String color;
  final String length;
  final int quantity;
  final bool sample;

  /// Stable identity of a cart line (mirrors `CartItem.key`).
  String get key =>
      sample ? '$productId-$color-sample' : '$productId-$color-$length';

  @override
  List<Object?> get props => [productId, color, length, quantity, sample];
}
