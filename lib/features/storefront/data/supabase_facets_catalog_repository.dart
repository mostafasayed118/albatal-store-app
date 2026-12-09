import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/money.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../core/utils/safe_parse.dart';
import '../domain/entities/catalog_facets.dart';
import '../domain/entities/catalog_filters.dart';
import '../domain/repositories/catalog_repository.dart';
import 'catalog_memory_cache.dart';

/// Server-side facet values (085) for the catalog filters.
///
/// Extracted from `SupabaseCatalogRepository` (P1-06): owns only the
/// per-filter-signature facets cache. Entries are stamped with the
/// shared [CatalogMemoryCache.generation] they were filled under, so a
/// wholesale snapshot replacement (the old `_setCache` clearing both
/// query caches) invalidates them exactly as before.
final class SupabaseFacetsCatalogRepository implements CatalogFacetsRepository {
  SupabaseFacetsCatalogRepository({
    required SupabaseClient client,
    required CatalogMemoryCache cache,
  })  : _client = client,
        _cache = cache;

  final SupabaseClient _client;
  final CatalogMemoryCache _cache;

  /// Facet cache keyed by the full filter signature (085).
  final Map<String, ({CatalogFacets facets, DateTime at, int generation})>
      _facetsCache = {};

  /// Filter-only RPC parameter mapping (shared by pages and facets so the
  /// two calls can never send different filter semantics).
  static Map<String, dynamic> catalogFacetsParams({
    required CatalogFilters filters,
  }) =>
      {
        'p_query': filters.query.trim(),
        'p_category': filters.category,
        'p_min_price': filters.priceMin.minorUnits,
        'p_max_price': filters.priceMax.minorUnits,
        'p_color': filters.colorFilter,
        'p_min_rating': filters.minRating,
        'p_in_stock': filters.inStockOnly,
        'p_sell_by_length': filters.sellByLengthOnly,
        'p_remnants': filters.remnantsOnly,
        'p_weight': filters.weight.name,
        'p_width': filters.width.name,
        'p_fabric_keyword': filters.fabricKeyword.trim(),
      };

  /// Server-side facet values for [filters] (085).
  ///
  /// Missing RPC (pre-085) and transport failures both return [Failure];
  /// the cubit then clears facets and the UI derives bounds from the loaded
  /// pages, so the storefront never breaks before the migration is applied.
  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) async {
    final key = catalogFacetsParams(filters: filters).values.join('|');
    final cached = _facetsCache.remove(key);
    if (cached != null &&
        cached.generation == _cache.generation &&
        DateTime.now().difference(cached.at) < CatalogMemoryCache.ttl) {
      _facetsCache[key] = cached;
      return Success(cached.facets);
    }
    try {
      final value = await _client.rpc(
        'catalog_facets',
        params: catalogFacetsParams(filters: filters),
      );
      final map = safeMap(value);
      final rawColors = map['colors'];
      final colors = rawColors is List
          ? rawColors
              .whereType<String>()
              .where((color) => color.isNotEmpty)
              .toList()
          : <String>[];
      final rawCounts = map['categories'];
      final counts = <String, int>{};
      if (rawCounts is Map) {
        rawCounts.forEach((name, count) {
          if (name is String && count is num) counts[name] = count.toInt();
        });
      }
      final facets = CatalogFacets(
        minPrice: Money(safeInt(map, 'price_min')),
        maxPrice: Money(safeInt(map, 'price_max')),
        colors: colors,
        categoryCounts: counts,
        total: safeInt(map, 'total'),
      );
      _facetsCache[key] = (
        facets: facets,
        at: DateTime.now(),
        generation: _cache.generation,
      );
      // Evict the oldest entry instead of discarding every warm filter combo.
      if (_facetsCache.length > 20) {
        _facetsCache.remove(_facetsCache.keys.first);
      }
      return Success(facets);
    } on Exception catch (e) {
      return Failure(AppError('Failed to load catalog facets',
          cause: e, code: kFailureLoad));
    }
  }
}
