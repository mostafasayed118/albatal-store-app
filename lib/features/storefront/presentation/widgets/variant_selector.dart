import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/product.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../catalog_color_label.dart';
import '../cubit/product_details_cubit.dart';
import 'color_swatches.dart';
import 'fit_recommender_sheet.dart';
import 'metered_price_line.dart';
import 'pricing_tier_table.dart';
import 'quantity_stepper.dart';
import 'stock_badge.dart';

/// Color, length, and quantity selectors.
class VariantSelector extends StatelessWidget {
  const VariantSelector(
      {super.key,
      required this.product,
      required this.state,
      this.capabilities = ServerCheckoutCapabilities.fallback});
  final Product product;
  final DetailsState state;

  /// Server-driven checkout capabilities (P1-18), resolved at the
  /// composition root. Defaults to the compile-time fallback so
  /// pre-DI widget tests keep the historical behavior.
  final ServerCheckoutCapabilities capabilities;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cubit = context.read<ProductDetailsCubit>();
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.color, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: product.colors
                        .map((x) => ChoiceChip(
                              avatar: ColorSwatchDot(name: x),
                              label: Text(catalogColorLabel(l, x)),
                              selected: state.color == x,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              onSelected: (_) => cubit.color(x),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            StockBadge(stock: state.stock, l: l),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.length,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (product.sellByLength &&
                      capabilities.meteredCheckoutEnabled) ...[
                    // §10: cut-length stepper for sell-by-the-meter rolls
                    // (0.5 m steps, min cut clamped in the cubit).
                    Row(
                      children: [
                        IconButton(
                          tooltip: l.decreaseValue,
                          onPressed: () {
                            final current = double.tryParse(state.length) ??
                                product.minCutMeters ??
                                1.0;
                            cubit.setCutLength(current - 0.5);
                          },
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                            // One-decimal cut-length label, rendered inline
                            // (lengths are doubles, not Money minor units).
                            '${(double.tryParse(state.length) ?? product.minCutMeters ?? 1.0).toStringAsFixed(1)} ${l.unitM}'),
                        IconButton(
                          tooltip: l.increaseValue,
                          onPressed: () {
                            final current = double.tryParse(state.length) ??
                                product.minCutMeters ??
                                1.0;
                            cubit.setCutLength(current + 0.5);
                          },
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                    Text(l.sellByLengthNote,
                        style: Theme.of(context).textTheme.bodySmall),
                    // Wave C: running metered line price (tier-aware)
                    // + the wholesale tier ladder.
                    MeteredPriceLine(
                        product: product,
                        state: state,
                        capabilities: capabilities),
                    const SizedBox(height: 8),
                    PricingTierTable(
                        meters: double.tryParse(state.length) ?? 0,
                        capabilities: capabilities),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: const Icon(Icons.person_outline, size: 16),
                        label: Text(l.fitFinder),
                        onPressed: () => showFitRecommender(context, product),
                      ),
                    ),
                  ] else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: product.sizes
                          .map((x) => ChoiceChip(
                                label: Text(x),
                                selected: state.length == x,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                onSelected: (_) => cubit.length(x),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        icon: const Icon(Icons.person_outline, size: 16),
                        label: Text(l.fitFinder),
                        onPressed: () => showFitRecommender(context, product),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(l.quantity, style: Theme.of(context).textTheme.titleMedium),
            const Spacer(),
            QuantityStepper(
              quantity: state.quantity,
              onChanged: (v) => cubit.quantity(v),
              max: state.stock,
            ),
          ],
        ),
      ],
    );
  }
}
