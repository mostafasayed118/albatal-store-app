import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../generated/l10n/app_localizations.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/safe_bottom_bar.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../cubit/cart_cubit.dart';
import '../cubit/product_details_cubit.dart';
import 'metered_price_line.dart' show flashPctForProduct;

/// Stitch details CTA bar (spec §4/§5): a 72dp surface bar pinned at
/// `bottomNavigationBar` holding one gold [FilledButton], plus the
/// swatch entry point above it: an [OutlinedButton] that drops a
/// fixed-price sample line into the cart (migration 077 prices it
/// server-side; the button hides while the capability flag is off).
///
/// Token map: fill `scheme.secondary` #904D00, `controlRadius` 8,
/// EdgeInsetsDirectional.all(16) padding, label `labelLarge`.
/// The button calls [CartCubit.add] with the selected variant.
class AddToCartButton extends StatelessWidget {
  const AddToCartButton(
      {super.key,
      required this.state,
      required this.l,
      required this.scheme,
      this.capabilities = ServerCheckoutCapabilities.fallback});
  final DetailsState state;
  final AppLocalizations l;
  final ColorScheme scheme;

  /// Server-driven checkout capabilities (P1-18), resolved at the
  /// composition root. Defaults to the compile-time fallback so
  /// pre-DI widget tests keep the historical behavior.
  final ServerCheckoutCapabilities capabilities;

  @override
  Widget build(BuildContext context) {
    final p = state.product!;
    // Stitch CTA shows the live line total (unit price × quantity), like
    // "Add to Cart - EGP 1,700"; falls back to the plain label when the
    // product carries no price yet. Metered fabrics price per meter:
    // tiered per-meter × cut meters × quantity (Wave C). Both branches
    // price off the effective base (078: wholesale list price parity —
    // the server cross-checks metered line totals against it).
    final meters = p.sellByLength ? double.tryParse(state.length) : null;
    // Wave 1: price off the resolved variant base (wholesale list ??
    // price_override ?? catalog) with the active flash applied — the
    // exact math the server charges and the cart estimates with.
    final flashPct = flashPctForProduct(context, p.id);
    final lineTotal = meters != null
        ? meteredLineTotalWithTier(
            p.meteredBasePriceFor(state.color),
            meters,
            tierDiscountPercent(meters, tiers: capabilities.tiers),
            quantity: state.quantity,
            flashPct: flashPct,
          )
        : Money(fixedDiscountedUnitMinor(
                p.effectivePriceFor(state.color, state.length).minorUnits,
                flashPct)) *
            state.quantity;
    final label = state.inStock && lineTotal.minorUnits > 0
        ? l.addToCartTotal(moneyText(l, lineTotal))
        : (state.inStock ? l.addToCart : l.outOfStock);
    // Swatch entry point: one sample per color, idempotent by
    // construction (CartCubit.addSample no-ops on re-tap), priced
    // server-side at the fixed sample price — never from this label.
    final showSample = capabilities.sampleCheckoutEnabled && state.inStock;
    return SafeBottomBar(
      color: scheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSample) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.palette_outlined),
              label: Text(l.orderSample),
              onPressed: () {
                context.read<CartCubit>().addSample(p, color: state.color);
                showConfirmation(context, l.sampleAdded);
              },
            ),
            const SizedBox(height: 8),
          ],
          StitchPrimaryCta(
            label: label,
            showArrow: false,
            onPressed: state.inStock
                ? () {
                    context.read<CartCubit>().add(p,
                        color: state.color,
                        length: state.length,
                        quantity: state.quantity);
                    // Same acknowledgment vocabulary as the home flash-sale
                    // add: physical tick + floating confirmation.
                    showConfirmation(context, l.addedToCart);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
