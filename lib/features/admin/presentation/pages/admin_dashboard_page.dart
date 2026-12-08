import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../domain/entities/admin_order.dart';
import '../cubit/admin_cubit.dart';
import '../cubit/admin_low_stock_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dashboard/admin_action_tile.dart';
import '../widgets/dashboard/admin_stat_card.dart';

/// Admin dashboard home — shows order stats and quick actions.
class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  @override
  void initState() {
    super.initState();
    // The dashboard previously only rendered whatever sat in the cubit;
    // a fresh session landed on permanently-empty stats. Load on entry,
    // like every other admin surface. Sequential so a non-admin's final
    // state is the access-denied error, not a race between loaders.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final cubit = context.read<AdminCubit>();
      final lowStock = context.read<AdminLowStockCubit>();
      await cubit.loadOrders();
      if (!mounted) return;
      await lowStock.loadLowStockProducts();
      if (!mounted) return;
      await cubit.checkAdmin();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l.adminDashboard)),
      body: BlocBuilder<AdminCubit, AdminState>(
        builder: (context, state) =>
            BlocBuilder<AdminLowStockCubit, AdminLowStockState>(
          builder: (context, stock) {
            if (state.status == AdminStatus.loading ||
                stock.status == AdminStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminStatus.error) {
              // Reload the data; the old handler only cleared the error
              // flag, leaving the dashboard empty on the "retry".
              return AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                onRetry: () {
                  context.read<AdminCubit>()
                    ..clearError()
                    ..loadOrders()
                    ..checkAdmin();
                  context.read<AdminLowStockCubit>()
                    ..clearError()
                    ..loadLowStockProducts();
                },
              );
            }
            if (stock.status == AdminStatus.error) {
              return AdminErrorFeedback(
                errorCode: stock.errorCode,
                errorMessage: stock.errorMessage,
                onRetry: () => context.read<AdminLowStockCubit>()
                  ..clearError()
                  ..loadLowStockProducts(),
              );
            }
            // Responsive stat row: three across on desktop, two on tablet,
            // stacked on phones. Quick actions stay a single readable column.
            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final columns = width >= 1000 ? 3 : (width >= 700 ? 2 : 1);
                final statWidth = (width - 32 - (columns - 1) * 12) / columns;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: statWidth,
                          child: AdminStatCard(
                            title: l.totalOrders,
                            value: '${state.orders.length}',
                            icon: Icons.receipt_long,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        SizedBox(
                          width: statWidth,
                          child: AdminStatCard(
                            title: l.pendingOrders,
                            value:
                                '${state.orders.where((o) => o.status == AdminOrderStatus.placed).length}',
                            icon: Icons.pending_actions,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                        ),
                        SizedBox(
                          width: statWidth,
                          child: AdminStatCard(
                            title: l.lowStock,
                            value: '${stock.products.length}',
                            icon: Icons.warning_amber,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text(l.quickActions,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    AdminActionTile(
                      icon: Icons.receipt_long,
                      title: l.orderQueue,
                      subtitle: l.viewAllOrders,
                      onTap: () => context.push(Routes.adminOrders),
                    ),
                    // InstaPay proof review (082): customers could submit
                    // transfer proofs, but no admin surface could list,
                    // approve or reject the pending ones — the payment
                    // stayed pending forever.
                    AdminActionTile(
                      icon: Icons.account_balance_outlined,
                      title: l.adminInstapayTitle,
                      subtitle: l.adminInstapaySubtitle,
                      onTap: () => context.push(Routes.adminInstapay),
                    ),
                    AdminActionTile(
                      icon: Icons.inventory_2_outlined,
                      title: l.inventory,
                      subtitle: l.manageStock,
                      onTap: () => context.push(Routes.adminInventory),
                    ),
                    AdminActionTile(
                      icon: Icons.shopping_bag_outlined,
                      title: l.catalog,
                      subtitle: l.manageProducts,
                      onTap: () => context.push(Routes.adminCatalog),
                    ),
                    // Migration 092 shipped the collections editor, but only the
                    // desktop sidebar linked it — and the rail is hidden below
                    // 1000px, leaving phones with no way to create a collection.
                    AdminActionTile(
                      icon: Icons.collections_bookmark_outlined,
                      title: l.adminCollections,
                      subtitle: l.adminCollectionNew,
                      onTap: () => context.push(Routes.adminCollections),
                    ),
                    // Promo codes (§8): the page, cubit and repository methods
                    // shipped with no destination, so a coupon could be
                    // redeemed at checkout but never created.
                    AdminActionTile(
                      icon: Icons.local_offer_outlined,
                      title: l.adminCoupons,
                      subtitle: l.adminAddCoupon,
                      onTap: () => context.push(Routes.adminCoupons),
                    ),
                    // 078 B2B: negotiated wholesale prices need a management
                    // surface — without this tile the RPCs are unreachable.
                    AdminActionTile(
                      icon: Icons.sell_outlined,
                      title: l.adminWholesalePrices,
                      subtitle: l.adminAddWholesalePrice,
                      onTap: () => context.push(Routes.adminWholesalePrices),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
