import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/features/storefront/data/order_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encode writes the cancelledAt ISO timestamp when present', () {
    final cancelled = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final order = Order(
      id: 'ORD-CANCEL-1',
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: OrderStatus.cancelled,
      placedAt: DateTime.utc(2026, 1, 1),
      paymentMethod: 'Card',
      cancelledAt: cancelled,
    );

    final encoded = OrderCodec.encode(order);
    expect(encoded['cancelledAt'], cancelled.toIso8601String());
  });
}
