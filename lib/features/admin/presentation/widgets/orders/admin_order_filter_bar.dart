import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../generated/l10n/app_localizations.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../../domain/entities/admin_order.dart';
import '../../cubit/admin_orders_filter_cubit.dart';

/// Label for a raw `orders.payment_method` value.
///
/// Known values use the same copy as checkout; anything the schema adds
/// later falls back to the raw value instead of hiding the filter.
String adminPaymentMethodLabel(AppLocalizations l, String? raw) =>
    switch (raw) {
      null => l.adminAll,
      'cod' => l.cashOnDelivery,
      'instapay' => l.instapay,
      'paymob_card' || 'card' => l.creditCard,
      _ => raw,
    };

String adminDateRangeLabel(AppLocalizations l, AdminOrderDateRange range) =>
    switch (range) {
      AdminOrderDateRange.all => l.adminAll,
      AdminOrderDateRange.today => l.adminToday,
      AdminOrderDateRange.last7Days => l.adminLast7Days,
      AdminOrderDateRange.last30Days => l.adminLast30Days,
    };

/// Search + payment + date controls above the admin order queue.
///
/// Every control is a view filter over the queue the status filter already
/// loaded — no repository call, and no filter option that no loaded order
/// can match (the payment menu is built from the rows themselves).
final class AdminOrderFilterBar extends StatefulWidget {
  const AdminOrderFilterBar({
    super.key,
    required this.filters,
    required this.orders,
  });

  final AdminOrdersFilterState filters;
  final List<AdminOrder> orders;

  @override
  State<AdminOrderFilterBar> createState() => _AdminOrderFilterBarState();
}

class _AdminOrderFilterBarState extends State<AdminOrderFilterBar> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    // Seed from the cubit: the page swaps this bar out for the loading
    // spinner on every reload, and the query survives in the cubit. An
    // empty field over a filtered list is a lie the admin cannot see.
    _controller = TextEditingController(text: widget.filters.orderSearch);
  }

  @override
  void didUpdateWidget(covariant AdminOrderFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.filters.orderSearch;
    if (_controller.text != query) {
      _controller.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final cubit = context.read<AdminOrdersFilterCubit>();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('adminOrderSearch'),
            controller: _controller,
            onChanged: cubit.setOrderSearch,
            decoration: InputDecoration(
              hintText: l.adminSearchOrders,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PopupMenuButton<String>(
                key: const ValueKey('adminOrderPaymentFilter'),
                tooltip: l.adminPaymentMethod,
                onSelected: (value) => cubit
                    .setPaymentFilter(value == _allSentinel ? null : value),
                itemBuilder: (_) => [
                  PopupMenuItem(value: _allSentinel, child: Text(l.adminAll)),
                  for (final method
                      in widget.filters.paymentMethodsFor(widget.orders))
                    PopupMenuItem(
                      value: method,
                      child: Text(adminPaymentMethodLabel(l, method)),
                    ),
                ],
                child: _FilterPill(
                  icon: Icons.credit_card,
                  label:
                      '${l.adminPaymentMethod}: ${adminPaymentMethodLabel(l, widget.filters.paymentFilter)}',
                  scheme: scheme,
                ),
              ),
              PopupMenuButton<AdminOrderDateRange>(
                key: const ValueKey('adminOrderDateFilter'),
                tooltip: l.adminDateRange,
                onSelected: cubit.setDateRange,
                itemBuilder: (_) => [
                  for (final range in AdminOrderDateRange.values)
                    PopupMenuItem(
                      value: range,
                      child: Text(adminDateRangeLabel(l, range)),
                    ),
                ],
                child: _FilterPill(
                  icon: Icons.calendar_today_outlined,
                  label:
                      '${l.adminDateRange}: ${adminDateRangeLabel(l, widget.filters.dateRange)}',
                  scheme: scheme,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sentinel for "every payment method": a `PopupMenuButton`'s null value
/// already means "dismissed", so null cannot also mean "all".
const _allSentinel = '*';

final class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.icon,
    required this.label,
    required this.scheme,
  });

  final IconData icon;
  final String label;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
