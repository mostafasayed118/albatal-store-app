import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_order.dart';
import '../../domain/entities/low_stock_variant.dart';
import '../../domain/repositories/admin_repository.dart';

// ─── States ────────────────────────────────────────────────

enum AdminStatus { initial, loading, ready, error }

/// Canonical payment-method key.
///
/// Migration 041 accepted `card` and 070 normalizes new writes to
/// `paymob_card` without backfilling, so both strings can exist in one
/// queue. The filter must treat them as the same method instead of showing
/// two identical labels that each hide the other's orders.
String normalizeAdminPaymentMethod(String raw) =>
    raw == 'card' ? 'paymob_card' : raw;

/// Client-side date window for the loaded order queue.
///
/// The queue is already fetched in full for the active status filter; these
/// windows only narrow what the admin is looking at, so no extra query is
/// issued and no server date arithmetic is implied.
enum AdminOrderDateRange {
  all,
  today,
  last7Days,
  last30Days;

  /// How many days back the window reaches, including today. Null means
  /// unbounded.
  int? get days => switch (this) {
        AdminOrderDateRange.all => null,
        AdminOrderDateRange.today => 1,
        AdminOrderDateRange.last7Days => 7,
        AdminOrderDateRange.last30Days => 30,
      };
}

final class AdminState extends Equatable {
  const AdminState({
    this.status = AdminStatus.initial,
    this.orders = const [],
    this.lowStockProducts = const [],
    this.selectedOrder,
    this.statusFilter,
    this.paymentFilter,
    this.dateRange = AdminOrderDateRange.all,
    this.orderSearch = '',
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

  /// Raw `orders.payment_method` value to narrow the queue to, or null for
  /// every method. The value comes from the loaded rows themselves (see
  /// [paymentMethods]), so the menu can never list a method no order uses.
  final String? paymentFilter;

  /// Date window applied to [AdminOrder.placedAt] (local time).
  final AdminOrderDateRange dateRange;

  /// Free-text search over order id and customer name, normalized to lower
  /// case. Empty means no search.
  final String orderSearch;

  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  /// Distinct payment methods present in the loaded queue, sorted so the
  /// menu is stable between builds.
  List<String> get paymentMethods {
    final values = orders
        .map((o) => o.paymentMethod)
        .whereType<String>()
        .where((m) => m.isNotEmpty)
        .map(normalizeAdminPaymentMethod)
        .toSet()
        .toList()
      ..sort();
    return values;
  }

  /// Memoized per instance via [Expando] — the same contract as
  /// `CatalogState`'s memo fields ("equal states always derive equal
  /// views"; memo data is deliberately NOT in `props`). An [Expando]
  /// keyed on `this` keeps [AdminState]'s constructor `const` (every
  /// memo-field approach would have broken ~20 const construction sites
  /// for a ≤50-row queue).
  static final Expando<
          ({Object key, List<AdminOrder> source, List<AdminOrder> filtered})>
      _filteredMemo = Expando('adminFilteredOrders');

  /// The loaded queue after status, payment, date and search filters.
  ///
  /// Memoized per state. The memo key carries the four filter inputs plus
  /// today's date, so a state keeps returning the same list all day and a
  /// new day re-derives the "today" window instead of serving yesterday's.
  List<AdminOrder> get filteredOrders {
    final query = orderSearch.trim().toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (statusFilter == null &&
        paymentFilter == null &&
        dateRange == AdminOrderDateRange.all &&
        query.isEmpty) {
      return orders;
    }
    final key = (statusFilter, paymentFilter, dateRange, query, today);
    final cached = _filteredMemo[this];
    if (cached != null &&
        cached.key == key &&
        identical(cached.source, orders)) {
      return cached.filtered;
    }
    final filtered = orders.where((o) => _matches(o, query, today)).toList();
    _filteredMemo[this] = (key: key, source: orders, filtered: filtered);
    return filtered;
  }

  bool _matches(AdminOrder order, String query, DateTime today) {
    if (statusFilter != null && order.status != statusFilter) return false;
    if (paymentFilter != null) {
      final method = order.paymentMethod;
      if (method == null ||
          normalizeAdminPaymentMethod(method) != paymentFilter) {
        return false;
      }
    }
    final days = dateRange.days;
    if (days != null) {
      // Day-based windows, local time: "today" starts at midnight and
      // "last 7 days" reaches six days back, matching the label's count.
      final boundary = today.subtract(Duration(days: days - 1));
      if (order.placedAt.toLocal().isBefore(boundary)) return false;
    }
    if (query.isEmpty) return true;
    final haystack = '${order.id} ${order.customerName ?? ''}'.toLowerCase();
    return haystack.contains(query);
  }

  AdminState copyWith({
    AdminStatus? status,
    List<AdminOrder>? orders,
    List<LowStockVariant>? lowStockProducts,
    AdminOrder? selectedOrder,
    AdminOrderStatus? statusFilter,
    String? paymentFilter,
    AdminOrderDateRange? dateRange,
    String? orderSearch,
    String? errorMessage,
    String? errorCode,
    bool clearSelectedOrder = false,
    bool clearStatusFilter = false,
    bool clearPaymentFilter = false,
  }) =>
      AdminState(
        status: status ?? this.status,
        orders: orders ?? this.orders,
        lowStockProducts: lowStockProducts ?? this.lowStockProducts,
        selectedOrder:
            clearSelectedOrder ? null : (selectedOrder ?? this.selectedOrder),
        statusFilter:
            clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
        paymentFilter:
            clearPaymentFilter ? null : (paymentFilter ?? this.paymentFilter),
        dateRange: dateRange ?? this.dateRange,
        orderSearch: orderSearch ?? this.orderSearch,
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
        paymentFilter,
        dateRange,
        orderSearch,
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

  /// Access probe for admin navigation hubs.
  ///
  /// Returns whether the current user is an admin. Repository errors
  /// propagate unchanged so each page keeps its localized copy.
  Future<bool> ensureAdmin() => _adminRepository.isCurrentUserAdmin();

  /// Check if current user is admin.
  Future<void> checkAdmin() async {
    final isAdmin = await _adminRepository.isCurrentUserAdmin();
    if (isClosed) return;
    if (!isAdmin) {
      // Code only (P2-38): the page localizes it via failureText; an
      // English message here would be dead copy next to the code.
      emit(state.copyWith(
        status: AdminStatus.error,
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

  /// Narrows the loaded queue without a server round-trip. The three
  /// setters below are view-only: they never call the repository, because
  /// the status filter already fetched the queue they operate on.
  void setOrderSearch(String value) {
    if (state.orderSearch == value) return;
    emit(state.copyWith(orderSearch: value));
  }

  void setPaymentFilter(String? method) {
    if (state.paymentFilter == method) return;
    emit(state.copyWith(
      paymentFilter: method,
      clearPaymentFilter: method == null,
    ));
  }

  void setDateRange(AdminOrderDateRange range) {
    if (state.dateRange == range) return;
    emit(state.copyWith(dateRange: range));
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
    // P2-52: when the order is loaded, its entity guards decide —
    // a caller bypassing the UI cannot jump paid straight to shipped.
    // Unknown orders (not in state) pass through to the server RPC,
    // which remains the final authority.
    final known = _knownOrder(orderId);
    if (known != null && !_canTransitionTo(known, status)) {
      emit(state.copyWith(
        status: AdminStatus.error,
        errorCode: kAdminOrderStatusInvalid,
      ));
      return;
    }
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

  /// The loaded copy of [orderId] (open detail first, then the queue),
  /// or null when this cubit has not loaded it.
  AdminOrder? _knownOrder(String orderId) {
    final selected = state.selectedOrder;
    if (selected != null && selected.id == orderId) return selected;
    for (final order in state.orders) {
      if (order.id == orderId) return order;
    }
    return null;
  }

  /// Whether [order]'s entity guards allow moving to [target]. Only
  /// the four fulfillment moves the UI offers are allowed; every other
  /// target (including refunded, which has its own RPC) is refused.
  static bool _canTransitionTo(AdminOrder order, AdminOrderStatus target) =>
      switch (target) {
        AdminOrderStatus.processing => order.canConfirm,
        AdminOrderStatus.shipped => order.canShip,
        AdminOrderStatus.delivered => order.canDeliver,
        AdminOrderStatus.cancelled => order.canCancel,
        _ => false,
      };

  /// Records a refund (accounting only) and reloads the detail. The page's
  /// listener confirms only once the reloaded order actually reads refunded.
  Future<void> markRefunded(String orderId, {String? note}) async {
    // P2-52: same guard for refunds — a loaded order that cannot be
    // refunded (e.g. a plain cancellation) never reaches the RPC.
    final known = _knownOrder(orderId);
    if (known != null && !known.canRefund) {
      emit(state.copyWith(
        status: AdminStatus.error,
        errorCode: kAdminRefundFailed,
      ));
      return;
    }
    final result =
        await _adminRepository.markOrderRefunded(orderId, note: note);
    if (isClosed) return;
    switch (result) {
      case Success():
        await loadOrders(status: state.statusFilter);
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
