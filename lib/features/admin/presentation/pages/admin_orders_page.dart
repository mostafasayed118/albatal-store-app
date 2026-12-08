import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/services/share_service.dart';
import '../../domain/entities/admin_order.dart';
import '../../domain/orders_csv_exporter.dart';
import '../admin_order_status_label.dart';
import '../cubit/admin_cubit.dart';
import '../cubit/admin_orders_filter_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dashboard/admin_kpi_strip.dart';
import '../widgets/dashboard/admin_order_tile.dart';
import '../widgets/orders/admin_order_filter_bar.dart';

/// Admin order queue — filter by status, export the view as CSV.
class AdminOrdersPage extends StatefulWidget {
  const AdminOrdersPage({super.key, required this.shareService});

  /// Share sink for the CSV export (feature-batch §14). Required,
  /// resolved at the composition root — the view never service-locates
  /// (audit DIP: no getIt in views); widget tests pass a recording fake.
  final ShareService shareService;

  @override
  State<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends State<AdminOrdersPage> {
  @override
  void initState() {
    super.initState();
    // Entering the queue always loads the unfiltered list (legacy
    // AdminCubit.loadOrders() cleared the status filter); reset the
    // view-only status filter to keep the bar and the queue in sync.
    context.read<AdminOrdersFilterCubit>().setStatusFilter(null);
    context.read<AdminCubit>().loadOrders();
  }

  /// Exports exactly the queue the admin is looking at — the filtered
  /// rows, not every loaded order — so the CSV always matches what the
  /// screen shows.
  Future<void> _exportCsv() async {
    final orders = _filteredOrders(context);
    if (orders.isEmpty) return;
    await widget.shareService.shareFile(
      fileName: ordersCsvFileName(DateTime.now()),
      content: buildOrdersCsv(orders),
      mimeType: 'text/csv',
    );
  }

  List<AdminOrder> _filteredOrders(BuildContext context) {
    final admin = context.read<AdminCubit>().state;
    return context.read<AdminOrdersFilterCubit>().state.applyTo(admin.orders);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(
        title: Text(l10n.orderQueue),
        actions: [
          // Exporting is only meaningful with rows to export, so the
          // action disables itself on an empty queue rather than sharing
          // a header-only file.
          BlocBuilder<AdminOrdersFilterCubit, AdminOrdersFilterState>(
            builder: (context, filters) => BlocBuilder<AdminCubit, AdminState>(
              buildWhen: (prev, next) =>
                  prev.status != next.status ||
                  !identical(prev.orders, next.orders),
              builder: (context, state) => IconButton(
                tooltip: l10n.exportOrdersCsv,
                onPressed: filters.applyTo(state.orders).isEmpty
                    ? null
                    : () => unawaited(_exportCsv()),
                icon: const Icon(Icons.share_outlined),
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('adminOrderStatusFilter'),
            icon: const Icon(Icons.filter_list),
            onSelected: (value) {
              final status =
                  value == _allStatuses ? null : _statusByName(value);
              context.read<AdminOrdersFilterCubit>().setStatusFilter(status);
              context.read<AdminCubit>().loadOrders(status: status);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: _allStatuses, child: Text(l10n.allOrders)),
              for (final status in const [
                AdminOrderStatus.placed,
                AdminOrderStatus.processing,
                AdminOrderStatus.shipped,
                AdminOrderStatus.delivered,
                AdminOrderStatus.cancelled,
              ])
                PopupMenuItem(
                  value: status.name,
                  child: Text(adminOrderStatusLabel(l10n, status)),
                ),
            ],
          ),
        ],
      ),
      body: BlocBuilder<AdminCubit, AdminState>(
        // Queue views only: order-detail loads and tier writes emit
        // without touching `orders` (audit 2026-09-21 perf LOW).
        buildWhen: (a, b) =>
            a.status != b.status || !identical(a.orders, b.orders),
        builder: (context, state) =>
            BlocBuilder<AdminOrdersFilterCubit, AdminOrdersFilterState>(
          builder: (context, filters) {
            if (state.status == AdminStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminStatus.error) {
              // A failed load must not read as an empty queue.
              return AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                onRetry: () => context.read<AdminCubit>().loadOrders(),
              );
            }
            final orders = filters.applyTo(state.orders);
            // KPIs describe the loaded queue, not the filtered view — they
            // are the frame's header, not a readout of the controls below.
            final awaiting = state.orders
                .where((o) =>
                    o.status == AdminOrderStatus.pending ||
                    o.status == AdminOrderStatus.placed)
                .length;
            // Money that was cancelled or refunded is not revenue.
            final revenueMinor = state.orders
                .where((o) =>
                    o.status != AdminOrderStatus.cancelled &&
                    o.status != AdminOrderStatus.refunded)
                .fold<int>(0, (sum, o) => sum + o.total.minorUnits);
            final scheme = Theme.of(context).colorScheme;
            // Distinguish "nothing ordered yet" from "the filters hid
            // everything": the second one is fixed by changing a filter,
            // not by refreshing.
            final filteredOut = state.orders.isNotEmpty && orders.isEmpty;
            final content = orders.isEmpty
                ? FeedbackView(
                    type: FeedbackViewType.empty,
                    icon: Icons.receipt_long_outlined,
                    title:
                        filteredOut ? l10n.noResultsFound : l10n.noOrdersFound,
                    body: filteredOut ? null : l10n.noOrdersFoundBody,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: orders.length,
                    itemBuilder: (_, i) => AdminOrderTile(order: orders[i]),
                  );
            return Column(
              children: [
                // Desktop-only: the strip is the frame's header, but
                // stacking three cards above a phone list costs more than
                // it explains.
                LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth >= 700
                      ? Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                              16, 12, 16, 0),
                          child: AdminKpiStrip(items: [
                            AdminKpi(
                              label: l10n.adminKpiOrders,
                              value: '${state.orders.length}',
                              icon: Icons.receipt_long,
                              color: scheme.primary,
                            ),
                            AdminKpi(
                              label: l10n.adminKpiAwaitingPayment,
                              value: '$awaiting',
                              icon: Icons.pending_actions,
                              color: scheme.secondary,
                            ),
                            AdminKpi(
                              label: l10n.adminKpiRevenue,
                              value: moneyText(l10n, Money(revenueMinor)),
                              icon: Icons.payments_outlined,
                              color: scheme.tertiary,
                            ),
                          ]),
                        )
                      : const SizedBox.shrink(),
                ),
                AdminOrderFilterBar(
                  filters: filters,
                  orders: state.orders,
                ),
                const SizedBox(height: 4),
                Expanded(child: content),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Sentinel for "all statuses": a null menu value means the menu was
/// dismissed, so it cannot also mean "clear the filter".
const _allStatuses = '*';

AdminOrderStatus? _statusByName(String name) {
  for (final status in AdminOrderStatus.values) {
    if (status.name == name) return status;
  }
  return null;
}
