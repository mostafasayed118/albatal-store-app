import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_order.dart';
import '../../domain/entities/low_stock_variant.dart';
import '../../domain/repositories/admin_repository.dart';

// ─── States ────────────────────────────────────────────────

enum AdminStatus { initial, loading, ready, error }

final class AdminState extends Equatable {
  const AdminState({
    this.status = AdminStatus.initial,
    this.orders = const [],
    this.lowStockProducts = const [],
    this.selectedOrder,
    this.statusFilter,
    this.errorMessage,
    this.errorCode,
  });

  final AdminStatus status;
  final List<AdminOrder> orders;
  final List<LowStockVariant> lowStockProducts;
  final AdminOrder? selectedOrder;

  /// Queue filter. Null shows every order; [AdminOrderStatus.unknown] is
  /// never assigned a filter (see [loadOrders]).
  final AdminOrderStatus? statusFilter;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  /// Memoized per instance via [Expando] — the same contract as
  /// `CatalogState`'s memo fields ("equal states always derive equal
  /// views"; memo data is deliberately NOT in `props`). An [Expando]
  /// keyed on `this` keeps [AdminState]'s constructor `const` (every
  /// memo-field approach would have broken ~20 const construction sites
  /// for a ≤50-row queue).
  static final Expando<
      ({
        AdminOrderStatus filter,
        List<AdminOrder> source,
        List<AdminOrder> filtered
      })> _filteredMemo = Expando('adminFilteredOrders');

  List<AdminOrder> get filteredOrders {
    final filter = statusFilter;
    if (filter == null) return orders;
    final cached = _filteredMemo[this];
    if (cached != null &&
        cached.filter == filter &&
        identical(cached.source, orders)) {
      return cached.filtered;
    }
    final filtered = orders.where((o) => o.status == filter).toList();
    _filteredMemo[this] = (filter: filter, source: orders, filtered: filtered);
    return filtered;
  }

  AdminState copyWith({
    AdminStatus? status,
    List<AdminOrder>? orders,
    List<LowStockVariant>? lowStockProducts,
    AdminOrder? selectedOrder,
    AdminOrderStatus? statusFilter,
    String? errorMessage,
    String? errorCode,
    bool clearSelectedOrder = false,
    bool clearStatusFilter = false,
  }) =>
      AdminState(
        status: status ?? this.status,
        orders: orders ?? this.orders,
        lowStockProducts: lowStockProducts ?? this.lowStockProducts,
        selectedOrder:
            clearSelectedOrder ? null : (selectedOrder ?? this.selectedOrder),
        statusFilter:
            clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [
        status,
        orders,
        lowStockProducts,
        selectedOrder,
        statusFilter,
        errorMessage,
        errorCode,
      ];
}

// ─── Cubit ─────────────────────────────────────────────────

/// Presentation-layer state machine for the admin screens.
///
/// Consumes `Result` values from [AdminRepository] — errors are
/// translated into user-safe [AdminState.errorMessage] strings here, the
/// single place admin failures become UI state. No exceptions are caught
/// (none escape the repository) and no raw row maps appear in state.
class AdminCubit extends Cubit<AdminState> {
  AdminCubit(this._adminRepository) : super(const AdminState());

  final AdminRepository _adminRepository;

  /// Request token for [loadOrders]. A response is applied only while it is
  /// still the newest queue read, so a slow filter cannot overwrite the queue
  /// the admin switched to in the meantime.
  int _ordersRequestId = 0;

  /// Request token for [loadOrderDetails]. Opening order B and then order A
  /// must never let B's slower response replace A's detail.
  int _detailsRequestId = 0;

  /// Check if current user is admin.
  Future<void> checkAdmin() async {
    final isAdmin = await _adminRepository.isCurrentUserAdmin();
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
    final requestId = ++_ordersRequestId;
    emit(state.copyWith(
      status: AdminStatus.loading,
      statusFilter: status,
      clearStatusFilter: status == null,
    ));
    final result = await _adminRepository.getAllOrders(status: status);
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
    final result = await _adminRepository.getOrderDetails(orderId);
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
        ? await _adminRepository.updateOrderStatus(
            orderId,
            status,
            trackingNumber: trackingNumber,
          )
        : await _adminRepository.updateOrderStatus(
            orderId,
            status,
            trackingNumber: trackingNumber,
            carrier: carrier,
          );
    if (isClosed) return;
    switch (result) {
      case Success():
        // Reload orders after status update so the queue reflects it.
        await loadOrders(status: state.statusFilter);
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

  /// Load low stock products.
  Future<void> loadLowStockProducts({int threshold = 5}) async {
    final result =
        await _adminRepository.getLowStockProducts(threshold: threshold);
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminStatus.ready,
          lowStockProducts: value,
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Update variant stock.
  Future<void> updateStock(String variantId, int newStock) async {
    final result = await _adminRepository.updateStock(variantId, newStock);
    if (isClosed) return;
    switch (result) {
      case Success():
        await loadLowStockProducts();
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
    final result = await _adminRepository.setMembershipTier(profileId, tier);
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
