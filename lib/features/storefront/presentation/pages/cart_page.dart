import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../cubit/cart_cubit.dart';
import '../widgets/cart_item_tile.dart';
import '../widgets/cart_promo_field.dart';
import '../widgets/cart_summary.dart';

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      appBar: const _CartAppBar(),
      body: BlocBuilder<CartCubit, CartState>(
        // Identity on the items list: the cubit always assigns a fresh
        // list on item changes, so same-instance emits (premium-flag
        // mirrors, error-message updates) skip the list rebuild while
        // status transitions and real item edits still rebuild.
        buildWhen: (previous, current) =>
            previous.status != current.status ||
            previous.isPremiumMember != current.isPremiumMember ||
            !identical(previous.items, current.items),
        builder: (context, s) {
          if (s.status == CartStatus.loading) {
            return const FeedbackView(type: FeedbackViewType.loading);
          }
          if (s.status == CartStatus.error) {
            return FeedbackView(
              type: FeedbackViewType.error,
              // Never force a re-read (it would overwrite live items with
              // the stale persisted cart). Retry the failed WRITE for the
              // items currently on screen so the cart survives a restart.
              onAction: () => context.read<CartCubit>().retryPersist(),
            );
          }
          if (s.items.isEmpty) {
            return FeedbackView(
              type: FeedbackViewType.empty,
              icon: Icons.shopping_bag_outlined,
              title: l.cartEmptyTitle,
              // Give the empty cart an exit back into the catalog instead of
              // dead-ending the user.
              actionLabel: l.startShopping,
              onAction: () => context.go(Routes.catalog),
            );
          }
          // Lazily built: a long cart no longer instantiates every
          // tile (plus summary + CTA) on each quantity change — only
          // visible rows build. The trailing footer holds the summary
          // and checkout action.
          return ListView.builder(
            // Directional padding keeps RTL layouts mirrored correctly.
            padding: const EdgeInsetsDirectional.all(16),
            itemCount: s.items.length + 1,
            itemBuilder: (context, index) {
              if (index < s.items.length) {
                return CartItemTile(item: s.items[index]);
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  const CartPromoField(),
                  const SizedBox(height: 16),
                  CartSummary(s),
                  const SizedBox(height: 16),
                  StitchPrimaryCta(
                    label: l.proceedToCheckout,
                    onPressed: () => context.push(Routes.checkout),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// App bar with the live item count and the clear-all control. A wrapper is
/// needed because [BlocBuilder] itself is not a [PreferredSizeWidget].
final class _CartAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _CartAppBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocBuilder<CartCubit, CartState>(
      buildWhen: (previous, current) =>
          !identical(previous.items, current.items),
      builder: (context, s) => AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(l.myCart),
            if (s.items.isNotEmpty)
              Text(
                l.itemsInCart(s.count),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        actions: [
          if (s.items.isNotEmpty)
            IconButton(
              key: const ValueKey('cartClear'),
              tooltip: l.clearAll,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => context.read<CartCubit>().clear(),
            ),
        ],
      ),
    );
  }
}
