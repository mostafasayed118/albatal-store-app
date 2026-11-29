import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/extensions/build_context_x.dart';
import '../catalog_sort_label.dart';
import '../cubit/catalog_cubit.dart';

/// Stitch Catalog control row: side-by-side Filter (n) and Sort pills plus
/// the results line above the 2-column grid. Both pills use the outline
/// token and the 12dp control radius so the Catalog reads like the frame.
class CatalogSortBar extends StatelessWidget {
  const CatalogSortBar({
    super.key,
    required this.state,
    this.activeFilterCount = 0,
    this.onFilterTap,
  });

  final CatalogState state;
  final int activeFilterCount;
  final VoidCallback? onFilterTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final catalog = context.read<CatalogCubit>();
    final border = BoxDecoration(
      border: Border.all(color: scheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('catalogFilterPill'),
                  onPressed: onFilterTap,
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(
                    '${l.filter} ($activeFilterCount)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: scheme.outlineVariant),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PopupMenuButton<CatalogSort>(
                  key: const ValueKey('catalogSortPill'),
                  tooltip: l.sortProducts,
                  initialValue: state.filters.sort,
                  onSelected: (sort) =>
                      catalog.applyFilters(state.filters.copyWith(sort: sort)),
                  itemBuilder: (_) => CatalogSort.values
                      .map((s) => PopupMenuItem(
                          value: s, child: Text(catalogSortLabel(l, s))))
                      .toList(),
                  child: Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: border,
                    child: Row(
                      children: [
                        Icon(Icons.swap_vert,
                            size: 18, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${l.sortProducts}: ${catalogSortLabel(l, state.filters.sort)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final total = state.facets?.total ?? state.allProducts.length;
              final size = catalog.pageSizeInUse;
              final start =
                  state.allProducts.isEmpty ? 0 : state.pageIndex * size + 1;
              final end = start == 0
                  ? 0
                  : (start + size - 1 > total ? total : start + size - 1);
              final captionStyle =
                  Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      );
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      l.showingResults(start, end, total),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: captionStyle,
                    ),
                  ),
                  Text(
                    l.curatedQuality,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: captionStyle,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
