import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/product.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../cubit/cart_cubit.dart';
import '../cubit/wishlist_cubit.dart';
import 'product_image_placeholder.dart';
import 'quantity_stepper.dart';

/// A single cart item card with quantity controls, remove, and save-for-later.
///
/// Extracted from [CartPage] to keep the page's build method focused on
/// layout rather than per-item presentation. The dismiss-with-undo logic
/// lives here because it coordinates two cubits (CartCubit + WishlistCubit)
/// and owns the SnackBar lifecycle.
class CartItemTile extends StatelessWidget {
  const CartItemTile(
      {super.key, required this.item, this.tiers = kWholesaleTiers});
  final CartItem item;

  /// Ladder the line estimate prices off: the cart state's
  /// server-driven tiers when built from the cart page (P1-18
  /// parity), the compile-time fallback in standalone harnesses.
  final List<WholesaleTier> tiers;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(item.key),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        color: scheme.error,
        child: Icon(Icons.delete_outline, color: scheme.onError),
      ),
      confirmDismiss: (_) async {
        final cart = context.read<CartCubit>();
        final product = item.product;
        final color = item.color;
        final length = item.length;
        final quantity = item.quantity;
        final isSample = item.sample;
        final itemKey = item.key;
        final name = product.name;
        cart.remove(itemKey);
        hapticWarning();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('${l.remove} $name'),
              action: SnackBarAction(
                label: l.undo,
                onPressed: () => isSample
                    ? cart.addSample(product, color: color)
                    : cart.add(product,
                        color: color, length: length, quantity: quantity),
              ),
            ),
          );
        }
        return false;
      },
      child: AppCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ProductImagePlaceholder(
                imageColor: item.product.imageColor,
                imageAsset: item.product.imageAsset,
                semanticsLabel: item.product.name,
                // 72px slot at ~2x dpr: no full-resolution decode for a
                // thumbnail.
                cacheExtent: 144,
                constraints:
                    const BoxConstraints.tightFor(width: 72, height: 72),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.product.name,
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(item.sample
                        ? '${item.color} · ${l.sampleLineItem}'
                        : '${item.color} · ${item.length}'),
                    Text(moneyText(l, item.effectiveLineTotalWithTiers(tiers))),
                    if (!item.sample)
                      QuantityStepper(
                        quantity: item.quantity,
                        onChanged: (q) =>
                            context.read<CartCubit>().update(item.key, q),
                      ),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: () {
                            hapticWarning();
                            context.read<CartCubit>().remove(item.key);
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.error,
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsetsDirectional.symmetric(
                                horizontal: 12),
                            textStyle: Theme.of(context).textTheme.labelLarge,
                          ),
                          child: Text(l.remove),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            context
                                .read<WishlistCubit>()
                                .toggle(item.product.id);
                            context.read<CartCubit>().remove(item.key);
                          },
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsetsDirectional.symmetric(
                                horizontal: 12),
                            textStyle: Theme.of(context).textTheme.labelLarge,
                          ),
                          icon: const Icon(Icons.bookmark_border, size: 18),
                          label: Text(l.saveForLater),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
