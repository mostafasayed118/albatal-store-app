import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/catalog_category_label.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../domain/entities/catalog_filters.dart';
import '../catalog_fabric_label.dart';
import '../cubit/catalog_cubit.dart';

/// Horizontal scrollable chips showing active filters with "Clear all".
class ActiveFiltersBar extends StatelessWidget {
  const ActiveFiltersBar({
    super.key,
    required this.state,
    required this.onClearAll,
  });

  final CatalogState state;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final catalog = context.read<CatalogCubit>();
    final chips = <Widget>[];

    if (state.filters.category != 'All') {
      chips.add(_filterChip(
        label: catalogCategoryLabel(l, state.filters.category),
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(category: 'All')),
      ));
    }
    if (state.filters.colorFilter.isNotEmpty) {
      chips.add(_filterChip(
        label: state.filters.colorFilter,
        onDeleted: () => catalog
            .applyFilters(state.filters.copyWith(clearColorFilter: true)),
      ));
    }
    if (state.filters.priceMin > Money.zero ||
        state.filters.priceMax < CatalogPriceBounds.unboundedMax) {
      chips.add(_filterChip(
        label:
            '${moneyText(l, state.filters.priceMin)} – ${moneyText(l, state.filters.priceMax)}',
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(resetPrice: true)),
      ));
    }
    if (state.filters.weight != FabricWeight.any) {
      chips.add(_filterChip(
        label: fabricWeightLabel(l, state.filters.weight),
        onDeleted: () => catalog
            .applyFilters(state.filters.copyWith(weight: FabricWeight.any)),
      ));
    }
    if (state.filters.width != FabricWidth.any) {
      chips.add(_filterChip(
        label: fabricWidthLabel(l, state.filters.width),
        onDeleted: () => catalog
            .applyFilters(state.filters.copyWith(width: FabricWidth.any)),
      ));
    }
    if (state.filters.fabricKeyword.isNotEmpty) {
      chips.add(_filterChip(
        label: state.filters.fabricKeyword,
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(fabricKeyword: '')),
      ));
    }
    if (state.filters.inStockOnly) {
      chips.add(_filterChip(
        label: l.inStockOnly,
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(inStockOnly: false)),
      ));
    }
    if (state.filters.sellByLengthOnly) {
      chips.add(_filterChip(
        label: l.sellByLengthOnly,
        onDeleted: () => catalog
            .applyFilters(state.filters.copyWith(sellByLengthOnly: false)),
      ));
    }
    if (state.filters.minRating > 0) {
      chips.add(_filterChip(
        label: '${l.minRating} ${state.filters.minRating}+',
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(minRating: 0)),
      ));
    }
    if (state.filters.remnantsOnly) {
      chips.add(_filterChip(
        label: l.remnantsOnly,
        onDeleted: () =>
            catalog.applyFilters(state.filters.copyWith(remnantsOnly: false)),
      ));
    }

    // P2-02: the row is 64px (48px chips + 8px padding top/bottom) so
    // each chip, and its delete target, really spans the 48px minimum
    // instead of being squeezed into a 32px chip inside a 48px row.
    return SizedBox(
      height: 64,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        scrollDirection: Axis.horizontal,
        children: [
          ...chips,
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: ActionChip(
                label: Text(l.clearAll),
                onPressed: onClearAll,
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip({required String label, required VoidCallback onDeleted}) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      // P2-02: padded tap target + standard density, pinned explicitly
      // so a global theme density can never shrink the delete target
      // below the 48px minimum again (was shrinkWrap + compact = 32px).
      child: Chip(
        label: Text(label),
        onDeleted: onDeleted,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      ),
    );
  }
}
