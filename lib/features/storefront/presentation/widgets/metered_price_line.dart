import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/product.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../cubit/catalog_cubit.dart';
import '../cubit/product_details_cubit.dart';

/// Active flash percent for [productId] from the app-scoped catalog
/// cubit (Wave 1, AUD-002), resolved with the server's deterministic
/// selection. Pre-DI harnesses without a catalog cubit degrade to 0.
int flashPctForProduct(BuildContext context, String productId) {
  try {
    return selectFlashDiscountPct(
        context.read<CatalogCubit>().state.flashSales, productId);
  } catch (_) {
    return 0;
  }
}

/// Live "price × meters × quantity" estimate under the cut selector.
///
/// Extracted from `variant_selector.dart` verbatim (was private
/// `_MeteredPriceLine`).
class MeteredPriceLine extends StatelessWidget {
  const MeteredPriceLine(
      {super.key,
      required this.product,
      required this.state,
      this.capabilities = ServerCheckoutCapabilities.fallback});
  final Product product;
  final DetailsState state;

  /// Server-driven checkout capabilities (P1-18). Defaults to the
  /// compile-time fallback ladder.
  final ServerCheckoutCapabilities capabilities;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final meters = double.tryParse(state.length);
    if (meters == null) return const SizedBox.shrink();
    final total = meteredLineTotalWithTier(
      // Wave 1: resolved base (wholesale list ?? 1m override ?? catalog)
      // with flash stacked — the RPC cross-checks exactly this math.
      product.meteredBasePriceFor(state.color),
      meters,
      tierDiscountPercent(meters, tiers: capabilities.tiers),
      quantity: state.quantity,
      flashPct: flashPctForProduct(context, product.id),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        l.cutLengthEstimatedTotal(moneyText(l, total)),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
