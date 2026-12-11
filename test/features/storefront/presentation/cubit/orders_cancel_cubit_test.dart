import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

Order _order(String id, OrderStatus status) => Order(
      id: id,
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: status,
      placedAt: DateTime.utc(2026, 1, 1),
      paymentMethod: 'cod',
    );

class _Repo implements OrdersRepository {
  _Repo(this.orders);

  List<Order> orders;
  Result<void>? cancelResult;
  Completer<Result<void>>? pendingCancel;

  /// Simulates the post-cancel refresh failing (server flake).
  bool failRead = false;

  @override
  Future<Result<List<Order>>> readOrders() async => failRead
      ? const Failure(AppError('offline', code: 'load_failed'))
      : Success(orders);

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    if (failRead) {
      return const Failure(AppError('offline', code: 'load_failed'));
    }
    for (final order in orders) {
      if (order.id == orderId) return Success(order);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async {
    if (pendingCancel != null) return pendingCancel!.future;
    if (cancelResult is Success) {
      orders = [
        for (final order in orders)
          order.id == orderId
              ? order.copyWith(status: OrderStatus.cancelled)
              : order,
      ];
    }
    return cancelResult ?? const Success(null);
  }
}

void main() {
  test('cancel success reloads the server list and clears the in-flight id',
      () async {
    final repo = _Repo([_order('o1', OrderStatus.pending)])
      ..cancelResult = const Success(null);
    final cubit = OrdersCubit(repo);
    await cubit.restore();

    final result = await cubit.cancelOrder('o1');

    expect(result, isA<Success<void>>());
    expect(cubit.state.orders.single.status, OrderStatus.cancelled);
    expect(cubit.state.cancellingOrderId, isNull);
    await cubit.close();
  });

  test('a second cancellation is rejected while one is in flight', () async {
    final repo = _Repo([_order('o1', OrderStatus.pending)])
      ..pendingCancel = Completer<Result<void>>();
    final cubit = OrdersCubit(repo);
    await cubit.restore();

    final first = cubit.cancelOrder('o1');
    final result = await cubit.cancelOrder('o2');

    expect(result, isA<Failure<void>>());
    expect((result as Failure).error.code, 'order_cancel_failed');
    repo.pendingCancel!.complete(const Success(null));
    await first;
    await cubit.close();
  });

  test('cancel failure keeps the order and clears the in-flight id', () async {
    final repo = _Repo([_order('o1', OrderStatus.pending)])
      ..cancelResult =
          const Failure(AppError('nope', code: 'order_cancel_failed'));
    final cubit = OrdersCubit(repo);
    await cubit.restore();

    final result = await cubit.cancelOrder('o1');

    expect(result, isA<Failure<void>>());
    expect(cubit.state.orders.single.status, OrderStatus.pending);
    expect(cubit.state.cancellingOrderId, isNull);
    await cubit.close();
  });

  test('a failed post-cancel refresh still clears the in-flight id', () async {
    final repo = _Repo([_order('o1', OrderStatus.pending)])
      ..cancelResult = const Success(null);
    final cubit = OrdersCubit(repo);
    await cubit.restore();

    repo.failRead = true;
    final result = await cubit.cancelOrder('o1');

    expect(result, isA<Success<void>>());
    expect(cubit.state.cancellingOrderId, isNull);
    expect(cubit.state.status, OrdersStatus.ready);
    await cubit.close();
  });
}
