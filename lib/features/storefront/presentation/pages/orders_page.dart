import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/widgets/skeleton_loaders.dart';
import '../cubit/orders_cubit.dart';
import '../cubit/reorder_cubit.dart';
import '../widgets/order_list.dart';

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  /// Stitch filter pills filter within the current tab. Null means All.
  OrderStatus? _pillFilter;

  @override
  void initState() {
    super.initState();
    // The orders list is server-read: fetch on every open so newly
    // placed/updated orders appear. Previously the screen only
    // refreshed via the empty-state action button, so it stayed
    // empty forever for users who had orders (live-found 2026-09-03).
    context.read<OrdersCubit>().restore();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // Hoisted above the BlocBuilder: the controller used to be recreated
    // on every orders emit, resetting the selected tab mid-session.
    // ReorderCubit is app-scoped (provided in AlBatalApp) — this page
    // only renders the completion report.
    return BlocListener<ReorderCubit, ReorderState>(
      listener: (context, state) {
        if (state.status != ReorderStatus.done) return;
        var message = l.reorderAdded(state.addedCount);
        if (state.skippedNames.isNotEmpty) {
          message += ' ${l.reorderUnavailable(state.skippedNames.length)}';
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message),
        ));
        context.read<ReorderCubit>().reset();
      },
      child: DefaultTabController(
        length: 3,
        child: BlocBuilder<OrdersCubit, OrdersState>(
          builder: (context, state) {
            if (state.status == OrdersStatus.loading) {
              return Scaffold(
                appBar: AppBar(title: Text(l.myOrders)),
                body: const ResponsiveShell(child: OrdersSkeleton()),
              );
            }
            if (state.status == OrdersStatus.error) {
              return Scaffold(
                appBar: AppBar(title: Text(l.myOrders)),
                body: ResponsiveShell(
                  child: FeedbackView(
                    type: FeedbackViewType.error,
                    onAction: context.read<OrdersCubit>().restore,
                  ),
                ),
              );
            }
            return Scaffold(
              appBar: AppBar(
                title: Text(l.myOrders),
                bottom: TabBar(
                  tabs: [
                    Tab(text: l.active),
                    Tab(text: l.completed),
                    Tab(text: l.cancelled),
                  ],
                ),
              ),
              body: ResponsiveShell(
                child: Column(
                  children: [
                    SizedBox(
                      height: 48,
                      child: ListView(
                        key: const ValueKey('orderFilterPills'),
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 8),
                        children: [
                          for (final pill in <(OrderStatus?, String)>[
                            (null, l.orderFilterAll),
                            (OrderStatus.processing, l.processing),
                            (OrderStatus.shipped, l.shipped),
                            (OrderStatus.delivered, l.delivered),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.symmetric(
                                  horizontal: 4),
                              child: FilterChip(
                                key: ValueKey(
                                    'orderPill_${pill.$1?.name ?? 'all'}'),
                                label: Text(pill.$2),
                                selected: _pillFilter == pill.$1,
                                onSelected: (_) =>
                                    setState(() => _pillFilter = pill.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          OrderList(
                              orders: state.active,
                              emptyMessage: l.noActiveOrders,
                              isCompleted: false,
                              scheme: scheme,
                              onCancel: (order) => context
                                  .read<OrdersCubit>()
                                  .cancelOrder(order.id),
                              cancellingOrderId: state.cancellingOrderId,
                              pillFilter: _pillFilter,
                              onInvoice: (order) => context
                                  .push(Routes.orderInvoice, extra: order)),
                          OrderList(
                              orders: state.completed,
                              emptyMessage: l.noCompletedOrders,
                              isCompleted: true,
                              scheme: scheme,
                              onCancel: (order) => context
                                  .read<OrdersCubit>()
                                  .cancelOrder(order.id),
                              cancellingOrderId: state.cancellingOrderId,
                              pillFilter: _pillFilter,
                              onInvoice: (order) => context
                                  .push(Routes.orderInvoice, extra: order)),
                          OrderList(
                              orders: state.cancelled,
                              emptyMessage: l.noCancelledOrders,
                              isCompleted: true,
                              scheme: scheme,
                              cancellingOrderId: state.cancellingOrderId,
                              pillFilter: _pillFilter,
                              onInvoice: (order) => context
                                  .push(Routes.orderInvoice, extra: order)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
