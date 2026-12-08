import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../domain/entities/admin_order.dart';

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

/// View-only filters over the loaded admin order queue.
final class AdminOrdersFilterState extends Equatable {
  const AdminOrdersFilterState({
    this.statusFilter,
    this.paymentFilter,
    this.dateRange = AdminOrderDateRange.all,
    this.orderSearch = '',
  });

  /// Queue filter. Null shows every order; [AdminOrderStatus.unknown] is
  /// never assigned a filter (see `AdminCubit.loadOrders`).
  final AdminOrderStatus? statusFilter;

  /// Raw `orders.payment_method` value to narrow the queue to, or null for
  /// every method. The value comes from the loaded rows themselves (see
  /// [paymentMethodsFor]), so the menu can never list a method no order
  /// uses.
  final String? paymentFilter;

  /// Date window applied to [AdminOrder.placedAt] (local time).
  final AdminOrderDateRange dateRange;

  /// Free-text search over order id and customer name, normalized to lower
  /// case. Empty means no search.
  final String orderSearch;

  /// Distinct payment methods present in the loaded queue, sorted so the
  /// menu is stable between builds.
  List<String> paymentMethodsFor(List<AdminOrder> orders) {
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
  /// views"; memo data is deliberately NOT in `props`).
  static final Expando<
          ({Object key, List<AdminOrder> source, List<AdminOrder> filtered})>
      _filteredMemo = Expando('adminFilteredOrders');

  /// [orders] after status, payment, date and search filters.
  ///
  /// Memoized per state + source list. The memo key carries the four filter
  /// inputs plus today's date, so a state keeps returning the same list all
  /// day and a new day re-derives the "today" window instead of serving
  /// yesterday's.
  List<AdminOrder> applyTo(List<AdminOrder> orders) {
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

  AdminOrdersFilterState copyWith({
    AdminOrderStatus? statusFilter,
    String? paymentFilter,
    AdminOrderDateRange? dateRange,
    String? orderSearch,
    bool clearStatusFilter = false,
    bool clearPaymentFilter = false,
  }) =>
      AdminOrdersFilterState(
        statusFilter:
            clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
        paymentFilter:
            clearPaymentFilter ? null : (paymentFilter ?? this.paymentFilter),
        dateRange: dateRange ?? this.dateRange,
        orderSearch: orderSearch ?? this.orderSearch,
      );

  @override
  List<Object?> get props =>
      [statusFilter, paymentFilter, dateRange, orderSearch];
}

/// Owner of the order-queue filter state (extracted from `AdminCubit`).
///
/// The queue itself belongs to [AdminCubit]; this cubit only narrows what
/// the admin is looking at, so it never calls a repository.
final class AdminOrdersFilterCubit extends Cubit<AdminOrdersFilterState> {
  AdminOrdersFilterCubit() : super(const AdminOrdersFilterState());

  void setStatusFilter(AdminOrderStatus? status) {
    if (state.statusFilter == status) return;
    emit(state.copyWith(
      statusFilter: status,
      clearStatusFilter: status == null,
    ));
  }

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

  /// Drops every view filter (status included).
  void reset() => emit(const AdminOrdersFilterState());
}
