import 'package:flutter/foundation.dart';

import '../../../../core/entities/money.dart';

/// Server-computed facet values for the current catalog filters (085).
///
/// Each facet excludes its own dimension: [minPrice]/[maxPrice] ignore the
/// active price bounds, [colors] ignores the colour filter, and
/// [categoryCounts] ignores the category filter. [total] applies every
/// filter. The UI falls back to page-derived values when this is null
/// (pre-085 or a transient RPC failure).
final class CatalogFacets {
  const CatalogFacets({
    required this.minPrice,
    required this.maxPrice,
    required this.colors,
    required this.categoryCounts,
    required this.total,
  });

  final Money minPrice;
  final Money maxPrice;
  final List<String> colors;
  final Map<String, int> categoryCounts;
  final int total;

  bool get isEmpty => total == 0;

  @override
  bool operator ==(Object other) =>
      other is CatalogFacets &&
      other.minPrice == minPrice &&
      other.maxPrice == maxPrice &&
      other.total == total &&
      listEquals(other.colors, colors) &&
      mapEquals(other.categoryCounts, categoryCounts);

  @override
  int get hashCode => Object.hash(
        minPrice,
        maxPrice,
        total,
        Object.hashAll(colors),
        Object.hashAll(
          categoryCounts.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );
}
