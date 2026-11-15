import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/storefront/data/storefront_persistence.dart'
    show OrderCodec;
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/memory_storefront_persistence.dart';

Order _order() => Order(
      id: 'ORD-CLEAR-1',
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: OrderStatus.placed,
      placedAt: DateTime.utc(2026, 1, 1),
      paymentMethod: 'cod',
    );

void main() {
  test('clear drops the in-memory history and returns to initial', () async {
    final store = MemoryStorefrontPersistence()
      ..orderRecords = [OrderCodec.encode(_order())];
    final cubit = OrdersCubit(store);
    await cubit.restore();
    expect(cubit.state.orders, isNotEmpty);

    cubit.clear();

    expect(cubit.state.orders, isEmpty);
    expect(cubit.state.status, OrdersStatus.initial);
    await cubit.close();
  });
}
