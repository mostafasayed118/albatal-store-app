import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_order.dart';
import '../../domain/repositories/admin_access_port.dart';
import '../../domain/repositories/admin_customers_port.dart';
import '../../domain/repositories/admin_orders_port.dart';
import 'admin_status.dart';

export 'admin_orders_filter_cubit.dart'
    show AdminOrderDateRange, normalizeAdminPaymentMethod;
export 'admin_status.dart' show AdminStatus;

// ─── State ────────────────────────────────────────────────

/// Order-queue state owned by [AdminCubit].
///
/// View filters (status/payment/date/search) live in
/// `AdminOrdersFilterCubit`, low stock in `AdminLowStockCubit`.
final class AdminState extends Equatable {
  const AdminState({
    this.status = AdminStatus.initial,
    this.orders = const [],
    this.selectedOrder,
    this.errorMessage,
    this.errorCode,
  });

  final AdminStatus status;
  final List<AdminOrder> orders;

  /// Order opened in the detail page, if any.
  final AdminOrder? selectedOrder;

  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  AdminState copyWith({
    AdminStatus? status,
    List<AdminOrder>? orders,
    AdminOrder? selectedOrder,
    String? errorMessage,
    String? errorCode,
    bool clearSelectedOrder = false,
  }) =>
      AdminState(
        status: status ?? this.status,
        orders: orders ?? this.orders,
        selectedOrder:
            clearSelectedOrder ? null : (selectedOrder ?? this.selectedOrder),
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props =>
      [status, orders, selectedOrder, errorMessage, errorCode];
}

// ─── Cubit ─────────────────────────────────────────────────

/// Presentation-layer state machine for the admin order surfaces.
///
/// Consumes `Result` values from the narrow [AdminOrdersPort],
/// [AdminAccessPort] and [AdminCustomersPort] — errors are translated into
/// user-safe [AdminState.errorMessage] strings here, the single place admin
/// failures become UI state. No exceptions are caught (none escape the
/// repository) and no raw row maps appear in state.
class AdminCubit extends Cubit<AdminState> {
  AdminCubit(
    AdminOrdersPort orders, {
    required AdminAccessPort access,
    required AdminCustomersPort customers,
  })  : _orders = orders,
        _access = access,
        _customers = customers,
        super(const AdminState());

  final AdminOrdersPort _orders;
  final AdminAccessPort _access;
  final AdminCustomersPort _customers;

  /// Request token for [loadOrders]. A response is applied only while it is
  /// still the newest queue read, so a slow filter cannot overwrite the queue
  /// the admin switched to in the meantime.
  int _ordersRequestId = 0;

  /// Request token for [loadOrderDetails]. Opening order B and then order A
  /// must never let B's slower response replace A's detail.
  int _detailsRequestId = 0;

  /// Status of the latest queue read, replayed after a write so the reload
  /// keeps the queue the admin is looking at. Owned here (not in state):
  /// the view filter itself lives in `AdminOrdersFilterCubit`.
  AdminOrderStatus? _lastStatus;

  /// Access probe for admin navigation hubs.
  ///
  /// Returns whether the current user is an admin. Repository errors
  /// propagate unchanged so each page keeps its localized copy.
  Future<bool> ensureAdmin() => _access.isCurrentUserAdmin();

  /// Check if current user is admin.
  Future<void> checkAdmin() async {
    final isAdmin = await _access.isCurrentUserAdmin();
    if (isClosed) return;
    if (!isAdmin) {
      emit(state.copyWith(
        status: AdminStatus.error,
        errorMessage: 'Access denied: admin only',
        errorCode: kAdminAccessDenied,
      ));
    }
  }

  /// Load orders with optional status filter.
  Future<void> loadOrders({AdminOrderStatus? status}) async {
    _lastStatus = status;
    final requestId = ++_ordersRequestId;
    emit(state.copyWith(status: AdminStatus.loading));
    final result = await _orders.getAllOrders(status: status);
    if (isClosed || requestId != _ordersRequestId) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(status: AdminStatus.ready, orders: value));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Load order details.
  Future<void> loadOrderDetails(String orderId) async {
    final requestId = ++_detailsRequestId;
    // P1-5: never keep showing (or editing) the previously opened order
    // while a different id is loading or after its load fails.
    emit(state.copyWith(
      status: AdminStatus.loading,
      clearSelectedOrder: true,
    ));
    final result = await _orders.getOrderDetails(orderId);
    if (isClosed || requestId != _detailsRequestId) return;
    switch (result) {
      case Success(:final value):
        if (value == null) {
          emit(state.copyWith(
            status: AdminStatus.error,
            errorMessage: 'Order not found',
            errorCode: kAdminOrderNotFound,
            clearSelectedOrder: true,
          ));
        } else {
          emit(state.copyWith(
            status: AdminStatus.ready,
            selectedOrder: value,
          ));
        }
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
          clearSelectedOrder: true,
        ));
    }
  }

  /// Update order status.
  Future<void> updateOrderStatus(
    String orderId,
    AdminOrderStatus status, {
    String? trackingNumber,
    String? carrier,
  }) async {
    // Keep the legacy call shape when no carrier is supplied so existing
    // mocktail stubs (and the queue path) match exactly.
    final result = carrier == null
        ? await _orders.updateOrderStatus(
            orderId,
            status,
            trackingNumber: trackingNumber,
          )
        : await _orders.updateOrderStatus(
            orderId,
            status,
            trackingNumber: trackingNumber,
            carrier: carrier,
          );
    if (isClosed) return;
    switch (result) {
      case Success():
        // Reload orders after status update so the queue reflects it.
        await loadOrders(status: _lastStatus);
        if (isClosed) return;
        // The write is confirmed, so the open detail must stay valid even
        // when the new status no longer matches the active filter. Apply
        // the transition to the loaded detail instead of clearing it:
        // clearing rendered "order not found" right after a successful
        // update. Replacing it with the queue row would also drop the line
        // items the detail query fetched (queue rows carry none).
        final selected = state.selectedOrder;
        if (selected != null && selected.id == orderId) {
          emit(state.copyWith(
            selectedOrder: selected.copyWith(
              status: status,
              trackingNumber: trackingNumber,
              carrier: carrier,
            ),
          ));
        }
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Records a refund (accounting only) and reloads the detail. The page's
  /// listener confirms only once the reloaded order actually reads refunded.
  Future<void> markRefunded(String orderId, {String? note}) async {
    final result = await _orders.markOrderRefunded(orderId, note: note);
    if (isClosed) return;
    switch (result) {
      case Success():
        await loadOrders(status: _lastStatus);
        if (isClosed) return;
        await loadOrderDetails(orderId);
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Set a customer's membership tier via the admin-gated RPC
  /// (migration 046). On success the open order's customer card reflects
  /// the new tier immediately — the repository confirmed the write before
  /// this emits, so pages can verify acks against state like every other
  /// admin transition. Failures surface through the shared error channel.
  Future<void> setMembershipTier(String profileId, String tier) async {
    final result = await _customers.setMembershipTier(profileId, tier);
    if (isClosed) return;
    switch (result) {
      case Success():
        final selected = state.selectedOrder;
        if (selected != null && selected.customerId == profileId) {
          emit(state.copyWith(
            selectedOrder: selected.copyWith(customerTier: tier),
          ));
        }
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Clear selected order.
  void clearSelectedOrder() {
    // A detail read still in flight must not resurrect the page that was
    // just dismissed.
    _detailsRequestId++;
    emit(state.copyWith(clearSelectedOrder: true));
  }

  /// Clear error.
  void clearError() {
    if (state.status == AdminStatus.error) {
      emit(state.copyWith(status: AdminStatus.ready));
    }
  }
}
