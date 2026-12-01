import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/order.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import 'order_card.dart';

/// List of orders with an inviting empty state.
///
/// Empty tabs keep the tab's own message but gain a CTA back into the
/// catalog — "no active orders" alone dead-ends a new user on their
/// very first visit to this screen.
class OrderList extends StatelessWidget {
  const OrderList({
    super.key,
    required this.orders,
    required this.emptyMessage,
    required this.isCompleted,
    required this.scheme,
    this.onCancel,
    this.cancellingOrderId,
    this.pillFilter,
    this.onInvoice,
  });
  final List<Order> orders;
  final String emptyMessage;
  final bool isCompleted;
  final ColorScheme scheme;
  final Future<Result<void>> Function(Order order)? onCancel;
  final String? cancellingOrderId;

  /// Status selected in the Stitch filter pill row. Null means All.
  final OrderStatus? pillFilter;

  /// Customer invoice entry point (design screen 22).
  final void Function(Order order)? onInvoice;

  @override
  Widget build(BuildContext context) {
    final visible = pillFilter == null
        ? orders
        : orders.where((o) => o.status == pillFilter).toList();
    if (visible.isEmpty) {
      // The finish line for a first-time user: invite them to fill the
      // list instead of confirming it is empty. Outline style matches
      // the empty-state CTA contract (FeedbackView UX-039).
      return FeedbackView(
        type: FeedbackViewType.empty,
        icon: Icons.receipt_long_outlined,
        title: emptyMessage,
        body: context.l10n.emptyBody,
        actionLabel: context.l10n.continueShopping,
        onAction: () => context.go(Routes.catalog),
      );
    }
    return ListView.builder(
      padding: const EdgeInsetsDirectional.all(16),
      itemCount: visible.length,
      itemBuilder: (_, i) => OrderCard(
        order: visible[i],
        isCompleted: isCompleted,
        scheme: scheme,
        onCancel: onCancel,
        isCancelling: cancellingOrderId == visible[i].id,
        onInvoice: onInvoice,
      ),
    );
  }
}
