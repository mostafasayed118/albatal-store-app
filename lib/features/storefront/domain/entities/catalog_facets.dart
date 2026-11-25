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
      _listEquals(other.colors, colors) &&
      _mapEquals(other.categoryCounts, categoryCounts);

  @override
  int get hashCode => Object.hash(
        minPrice,
        maxPrice,
        total,
        Object.hashAll(colors),
        _mapHash(categoryCounts),
      );
}

/// Shallow ordered equality with the same semantics as `listEquals`:
/// identical instances short-circuit, then length and element `==`.
bool _listEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Shallow unordered equality with the same semantics as `mapEquals`:
/// identical instances short-circuit, then length, keys and values.
bool _mapEquals(Map<String, int> a, Map<String, int> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}

/// Order-independent hash to stay consistent with [_mapEquals]. The old
/// hash walked [categoryCounts.entries], so two equal maps inserted in a
/// different order could hash differently.
int _mapHash(Map<String, int> map) {
  var hash = 0;
  for (final entry in map.entries) {
    hash ^= Object.hash(entry.key, entry.value);
  }
  return hash;
}
