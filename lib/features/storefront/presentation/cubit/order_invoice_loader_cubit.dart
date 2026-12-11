import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/order.dart';
import '../../../../core/error/result.dart';
import '../../domain/repositories/orders_repository.dart';

/// States for the `/order-invoice/:id` loader (P2-24): the route carries
/// only the order id, so the cubit resolves it through the repository's
/// owner-scoped by-id read — orders older than the bounded history
/// cutoff still resolve. Data access lives here, not in the page, per
/// the presentation/data layering guard.
sealed class OrderInvoiceLoaderState {
  const OrderInvoiceLoaderState();
}

/// Fetch in flight (also the initial state).
final class OrderInvoiceLoading extends OrderInvoiceLoaderState {
  const OrderInvoiceLoading();
}

/// The order with the requested id was found.
final class OrderInvoiceReady extends OrderInvoiceLoaderState {
  const OrderInvoiceReady(this.order);

  final Order order;
}

/// The read failed, threw, or no order matched the id.
final class OrderInvoiceError extends OrderInvoiceLoaderState {
  const OrderInvoiceError();
}

/// Loads one order by id for the invoice route entry.
final class OrderInvoiceLoaderCubit extends Cubit<OrderInvoiceLoaderState> {
  OrderInvoiceLoaderCubit(this._repository)
      : super(const OrderInvoiceLoading());

  final OrdersRepository _repository;
  String? _orderId;

  /// Resolves [orderId] through the owner-scoped by-id read.
  Future<void> load(String orderId) async {
    _orderId = orderId;
    emit(const OrderInvoiceLoading());
    try {
      final result = await _repository.readOrderById(orderId);
      if (isClosed) return;
      if (result is Success<Order>) {
        emit(OrderInvoiceReady(result.value));
        return;
      }
      emit(const OrderInvoiceError());
    } catch (_) {
      if (!isClosed) emit(const OrderInvoiceError());
    }
  }

  /// Refetches the last requested order (retry affordance).
  Future<void> reload() {
    final orderId = _orderId;
    return orderId == null ? Future.value() : load(orderId);
  }
}
