import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/product.dart';
import '../../../core/error/result.dart';
import '../../../shared/services/storage_service.dart';
import '../domain/entities/catalog_facets.dart';
import '../domain/entities/catalog_filters.dart';
import '../domain/entities/catalog_page.dart';
import '../domain/entities/flash_sale.dart';
import '../domain/repositories/catalog_repository.dart';
import 'catalog_memory_cache.dart';
import 'catalog_persistent_cache.dart';
import 'supabase_core_catalog_repository.dart';
import 'supabase_facets_catalog_repository.dart';
import 'supabase_paging_catalog_repository.dart';

/// Supabase-backed catalog repository (composition facade, P1-06).
///
/// Fetches products, categories, and variants from the database so that
/// [Product.id] is always a real UUID — required by the server-side
/// `create_checkout_order` RPC which casts `product_id` to `UUID`.
///
/// The former 656-line god class is split by responsibility behind this
/// facade: [SupabaseCoreCatalogRepository] serves [CatalogRepository],
/// [SupabasePagingCatalogRepository] serves [CatalogPagingRepository],
/// and [SupabaseFacetsCatalogRepository] serves [CatalogFacetsRepository].
/// All three share one [CatalogMemoryCache] (the in-memory snapshot plus
/// the synchronous id index) with the persistent SharedPreferences cache
/// as the offline fallback — the cache behavior, RPC parameters, and
/// degrade paths are unchanged; only the ownership moved.
///
/// The cubit type-tests the instance for the paging/facets capability
/// interfaces, so the facade keeps implementing all three and DI
/// registers this one instance under each interface.
final class SupabaseCatalogRepository
    implements
        CatalogRepository,
        CatalogPagingRepository,
        CatalogFacetsRepository {
  SupabaseCatalogRepository({
    required SupabaseClient client,
    SharedPreferences? preferences,
    StorageService? storageService,
  })  : _client = client,
        _preferences = preferences,
        _storageService = storageService ?? StorageService(client: client);

  final SupabaseClient _client;
  final SharedPreferences? _preferences;
  final StorageService _storageService;

  /// The one shared snapshot/index every collaborator reads and writes.
  final CatalogMemoryCache _cache = CatalogMemoryCache();

  late final SupabaseCoreCatalogRepository _core =
      SupabaseCoreCatalogRepository(
    client: _client,
    cache: _cache,
    preferences: _preferences,
    storageService: _storageService,
  );

  late final SupabasePagingCatalogRepository _paging =
      SupabasePagingCatalogRepository(
    client: _client,
    cache: _cache,
    preferences: _preferences,
    storageService: _storageService,
    legacyFetchProducts: _core.fetchProducts,
  );

  late final SupabaseFacetsCatalogRepository _facets =
      SupabaseFacetsCatalogRepository(
    client: _client,
    cache: _cache,
  );

  /// Default page size for [fetchProducts] (see [kCatalogFetchPageSize]
  /// for the known-ceiling rationale).
  static const kCatalogPageSize = kCatalogFetchPageSize;

  /// RPC parameter mapping, extracted so cursor/sort math is unit-testable
  /// without a live Postgrest chain.
  @visibleForTesting
  static Map<String, dynamic> catalogPageParams({
    required CatalogFilters filters,
    CatalogCursor? cursor,
    int limit = 24,
  }) =>
      SupabasePagingCatalogRepository.catalogPageParams(
        filters: filters,
        cursor: cursor,
        limit: limit,
      );

  /// Filter-only RPC parameter mapping (shared by pages and facets).
  @visibleForTesting
  static Map<String, dynamic> catalogFacetsParams({
    required CatalogFilters filters,
  }) =>
      SupabaseFacetsCatalogRepository.catalogFacetsParams(filters: filters);

  /// Whether the last bounded fetch hit the page bound. Set by the base
  /// fetch and by the paging repository's unfiltered first page;
  /// preserved across cache-fresh short-circuits so the UI banner
  /// survives TTL hits. Surfaced to `CatalogState.isTruncated` by the
  /// cubit (instance member wins over the `CatalogTruncation` extension
  /// default, as before).
  bool get lastPageTruncated => _cache.lastPageTruncated;
  set lastPageTruncated(bool truncated) => _cache.lastPageTruncated = truncated;

  // ─── CatalogRepository (base) ─────────────────────────────

  @override
  Future<Result<List<Product>>> fetchProducts({int limit = kCatalogPageSize}) =>
      _core.fetchProducts(limit: limit);

  @override
  Future<Result<List<String>>> fetchCategories() => _core.fetchCategories();

  @override
  Future<Result<Product>> fetchProductById(String id) =>
      _core.fetchProductById(id);

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) =>
      _core.fetchRelated(
        category,
        excludeId: excludeId,
        limit: limit,
      );

  @override
  Product? findProductById(String id) => _core.findProductById(id);

  @override
  List<String> get defaultCategories => _core.defaultCategories;

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() =>
      _core.getActiveFlashSales();

  // ─── CatalogPagingRepository ──────────────────────────────

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) =>
      _paging.fetchCatalogPage(
        filters: filters,
        cursor: cursor,
        limit: limit,
      );

  @override
  Future<Result<List<Product>>> fetchProductsByIds(Iterable<String> ids) =>
      _paging.fetchProductsByIds(ids);

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) =>
      _paging.fetchSearchSuggestions(query, limit: limit);

  // ─── CatalogFacetsRepository ──────────────────────────────

  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) =>
      _facets.fetchCatalogFacets(filters: filters);

  // ─── Testing helpers ──────────────────────────────────────

  @visibleForTesting
  Future<void> persistCacheForTest(List<Product> products) =>
      persistCatalogCache(_preferences, products);

  @visibleForTesting
  Future<List<Product>?> restorePersistentCacheForTest() =>
      restoreCatalogCache(_preferences);

  @visibleForTesting
  void setCacheForTest(List<Product> products) => _cache.setCache(products);

  @visibleForTesting
  List<Product>? get cacheForTest => _cache.products;
}
