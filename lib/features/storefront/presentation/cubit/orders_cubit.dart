import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/order.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../domain/repositories/orders_repository.dart';

export '../../../../core/entities/order.dart';

enum OrdersStatus { initial, loading, ready, error }

final class OrdersState extends Equatable {
  OrdersState({
    this.orders = const [],
    this.status = OrdersStatus.ready,
    this.errorMessage,
    this.errorCode,
    this.cancellingOrderId,
  });

  final List<Order> orders;
  final OrdersStatus status;
  final String? errorMessage;

  /// Machine-readable class of the failure (see `failure_codes.dart`).
  /// The orders error surface renders generic copy today, but threading
  /// the code keeps the contract consistent with the other cubits and
  /// lets a future render localize via `failureText` (audit).
  final String? errorCode;

  /// The order currently awaiting a server cancellation response. No
  /// optimistic status flip: the row changes only after the server confirms
  /// and the list is reloaded.
  final String? cancellingOrderId;

  /// Lazy storage for the tab views (same pattern as CatalogState's
  /// `_CatalogMemos`): the orders page reads all three tabs per build,
  /// so each O(n) filter + O(k log k) sort runs once per state.
  final _OrdersMemos _m = _OrdersMemos();

  List<Order> get active {
    var cached = _m.active;
    if (cached == null) {
      cached = orders
          .where((o) =>
              o.status == OrderStatus.pending ||
              o.status == OrderStatus.placed ||
              o.status == OrderStatus.processing ||
              o.status == OrderStatus.shipped)
          .toList()
        ..sort((a, b) => b.placedAt.compareTo(a.placedAt));
      _m.active = cached;
    }
    return cached;
  }

  List<Order> get completed {
    var cached = _m.completed;
    if (cached == null) {
      cached = orders
          .where((o) =>
              o.status == OrderStatus.paid || o.status == OrderStatus.delivered)
          .toList()
        ..sort((a, b) => b.placedAt.compareTo(a.placedAt));
      _m.completed = cached;
    }
    return cached;
  }

  List<Order> get cancelled {
    var cached = _m.cancelled;
    if (cached == null) {
      cached = orders
          .where((o) =>
              o.status == OrderStatus.cancelled ||
              o.status == OrderStatus.expired ||
              o.status == OrderStatus.refunded)
          .toList()
        ..sort((a, b) => b.placedAt.compareTo(a.placedAt));
      _m.cancelled = cached;
    }
    return cached;
  }

  OrdersState copyWith({
    List<Order>? orders,
    OrdersStatus? status,
    String? errorMessage,
    String? errorCode,
    String? cancellingOrderId,
    bool clearCancelling = false,
  }) =>
      OrdersState(
        orders: orders ?? this.orders,
        status: status ?? this.status,
        errorMessage: errorMessage,
        errorCode: errorCode ?? this.errorCode,
        cancellingOrderId: clearCancelling
            ? null
            : (cancellingOrderId ?? this.cancellingOrderId),
      );

  @override
  List<Object?> get props =>
      [orders, status, errorMessage, errorCode, cancellingOrderId];
}

/// Per-state lazy storage for [OrdersState]'s tab views. Mutable by
/// design but never compared in equality.
class _OrdersMemos {
  List<Order>? active;
  List<Order>? completed;
  List<Order>? cancelled;
}

final class OrdersCubit extends Cubit<OrdersState> {
  OrdersCubit(this._repository)
      : super(OrdersState(status: OrdersStatus.initial));

  final OrdersRepository _repository;

  Future<void> restore() async {
    emit(state.copyWith(status: OrdersStatus.loading));
    final result = await _repository.readOrders();
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(OrdersState(orders: value, status: OrdersStatus.ready));
      case Failure(:final error):
        emit(state.copyWith(
          status: OrdersStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Drops the in-memory history without touching storage.
  ///
  /// Used on sign-out / account switch after the auth cubit has already
  /// wiped the encrypted snapshot store.
  void clear() {
    if (isClosed) return;
    emit(OrdersState(status: OrdersStatus.initial));
  }

  /// Cancels one order through the server and reloads the list so the row
  /// reflects the authoritative status. Returns the repository result so
  /// the card can show a localized success/failure message.
  Future<Result<void>> cancelOrder(String orderId) async {
    if (state.cancellingOrderId != null) {
      return const Failure(AppError('Another cancellation is in progress',
          code: kOrderCancelFailed));
    }
    emit(state.copyWith(cancellingOrderId: orderId));
    final result = await _repository.cancelOrder(orderId);
    if (isClosed) return result;
    switch (result) {
      case Success():
        // Quiet refresh: a loading skeleton would unmount the card before
        // its success snackbar can show. The server has confirmed the
        // transition, so replacing the list in place is not optimistic.
        final refreshed = await _repository.readOrders();
        if (isClosed) return result;
        refreshed.when(
          success: (orders) => emit(OrdersState(
            orders: orders,
            status: OrdersStatus.ready,
          )),
          failure: (_) => emit(state.copyWith(clearCancelling: true)),
        );
      case Failure():
        emit(state.copyWith(clearCancelling: true));
    }
    return result;
  }
}
