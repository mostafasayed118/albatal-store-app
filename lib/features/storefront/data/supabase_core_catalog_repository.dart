import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/product.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/extensions/iterable_x.dart';
import '../../../shared/services/storage_service.dart';
import '../domain/entities/flash_sale.dart';
import '../domain/repositories/catalog_repository.dart';
import 'catalog_memory_cache.dart';
import 'catalog_page_fetch.dart' as page_fetch;
import 'catalog_persistent_cache.dart';
import 'product_mapper.dart';

/// The base [CatalogRepository] surface: bounded full-catalog fetch,
/// categories, single-product lookup, related products, flash sales.
///
/// Extracted from `SupabaseCatalogRepository` (P1-06): paging and facets
/// live in their own repositories; all three share one
/// [CatalogMemoryCache] (injected, owned by the facade composition) so
/// the synchronous hydration index stays coherent across them.
/// Behavior is the former in-class logic verbatim, including the
/// offline degrade paths onto the persistent snapshot.
final class SupabaseCoreCatalogRepository implements CatalogRepository {
  SupabaseCoreCatalogRepository({
    required SupabaseClient client,
    required CatalogMemoryCache cache,
    StorageService? storageService,
    SharedPreferences? preferences,
  })  : _client = client,
        _cache = cache,
        _preferences = preferences,
        _storageService = storageService ?? StorageService(client: client);

  final SupabaseClient _client;
  final CatalogMemoryCache _cache;
  final SharedPreferences? _preferences;
  final StorageService _storageService;

  /// Adds products learned from a later page or an id lookup to the
  /// shared snapshot (see [CatalogMemoryCache.rememberProducts]) and
  /// persists the result when [persist] is set — the whole snapshot
  /// once one exists, the additions alone before the first snapshot
  /// lands.
  void _remember(List<Product> products, {required bool persist}) {
    final additions = _cache.rememberProducts(products);
    if (!persist || additions.isEmpty) return;
    unawaited(persistCatalogCache(_preferences, _cache.products ?? additions));
  }

  /// Loads the active product catalog.
  ///
  /// The network query is bounded to [limit] rows (audit Task 11) so a
  /// large table cannot stall the cold start — default
  /// [kCatalogFetchPageSize]. `.order('name')` is kept so the bounded
  /// page is deterministic, the offline-restore path is untouched (it
  /// reads the persistent cache, not the DB), and hitting the bound
  /// logs a truncation warning because all client-side
  /// search/filter/sort operate on this page only.
  @override
  Future<Result<List<Product>>> fetchProducts(
      {int limit = kCatalogFetchPageSize}) async {
    // Return cached data if still fresh — avoids redundant network calls
    // while keeping the in-memory cache warm for synchronous
    // findProductById.
    if (_cache.isFresh) return Success(_cache.products!);

    try {
      // Single query with embedded variant + image relations (see
      // [page_fetch.fetchCatalogPage]); the offline-restore path is
      // untouched (it reads the persistent cache, not the DB).
      final page = await page_fetch.fetchCatalogPage(
        client: _client,
        storageService: _storageService,
        productSelect: ProductCodec.productSelect,
        limit: limit,
      );
      final result = page.products;
      _cache.lastPageTruncated = page.truncated;
      _cache.setCache(result);

      // Persist to SharedPreferences for offline fallback.
      unawaited(persistCatalogCache(_preferences, result));

      return Success(result);
    } on Exception catch (e) {
      // On network failure, try persistent cache first (survives app
      // restart), then fall back to in-memory cache (same session only).
      final persistentCache = await restoreCatalogCache(_preferences);
      if (persistentCache != null) {
        _cache.setCache(persistentCache);
        return Success(persistentCache);
      }
      final stale = _cache.products;
      if (stale != null) return Success(stale);
      return Failure(
          AppError('Failed to load products', cause: e, code: kFailureLoad));
    }
  }

  @override
  Future<Result<List<String>>> fetchCategories() => Result.guard(() async {
        final rows = await _client
            .from('categories')
            .select('name')
            .eq('is_active', true)
            .order('sort_order');
        return rows
            .map((r) => safeString(r, 'name'))
            .where((n) => n.isNotEmpty)
            .toList();
      }, 'Failed to load categories', code: kFailureLoad);

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    // O(1) cache fast path — avoids network when fetchProducts() already
    // warmed the cache.
    final cached = _cache.findById(id);
    if (cached != null) return Success(cached);

    try {
      final row = await _client
          .from('products')
          .select(ProductCodec.productSelect)
          .eq('id', id)
          .single();

      final product = ProductCodec.listFromRows(
        [row],
        storageService: _storageService,
      ).firstOrNull;
      // A row that came back without a usable id/name is unusable — fail
      // closed rather than handing the UI a hollow product.
      if (product == null) {
        return const Failure(
            AppError('Failed to load product', code: kFailureLoad));
      }
      // Keep the id index and offline snapshot warm: cart hydration,
      // wishlist and a deep link to a page-one miss may resolve this
      // product later without another round-trip.
      _remember([product], persist: true);
      return Success(product);
    } on PostgrestException catch (e) {
      // single() throws PostgrestException (PGRST116) when no row matches.
      return Failure(
          AppError('Product not found', cause: e, code: kFailureNotFound));
    } on Exception catch (e) {
      // Offline cold start (Task #8): the in-memory index missed and the
      // network is gone. Restore the persistent cache once — a deep link
      // to a previously synced product still resolves from disk.
      final restored = await restoreCatalogCache(_preferences);
      if (restored != null) {
        _cache.setCache(restored);
        final hit = _cache.findById(id);
        if (hit != null) return Success(hit);
      }
      return Failure(
          AppError('Failed to load product', cause: e, code: kFailureLoad));
    }
  }

  /// Category-scoped related-products query.
  ///
  /// Filters server-side on the joined `categories.name` (inner join, so
  /// only products in [category] are returned), excludes [excludeId], and
  /// bounds the page to [limit] rows — the details strip no longer pulls
  /// the full catalog. Mapping skips unusable rows like [fetchProducts];
  /// transport errors degrade to a cache-derived strip (in-memory, else
  /// the persistent snapshot) and fail closed only when nothing is
  /// cached, so the cubit keeps the primary product either way.
  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async {
    if (category.isEmpty) return const Success(<Product>[]);
    try {
      // Filters before transforms: neq lives on the filter builder,
      // order/limit move to the transform builder (no filter ops after).
      final filtered = _client
          .from('products')
          .select(ProductCodec.productSelect)
          .eq('is_active', true)
          .eq('categories.name', category);
      final scoped = (excludeId != null && excludeId.isNotEmpty)
          ? filtered.neq('id', excludeId)
          : filtered;
      final rows = await scoped.order('name').limit(limit);

      return Success(ProductCodec.listFromRows(
        rows,
        storageService: _storageService,
      ));
    } on Exception catch (e) {
      // Offline degrade (Task #8): the related strip should not go blank
      // when a full catalog snapshot exists — derive the strip from the
      // in-memory cache, restoring the persistent cache on a cold start.
      var pool = _cache.products;
      if (pool == null) {
        final restored = await restoreCatalogCache(_preferences);
        if (restored != null) {
          _cache.setCache(restored);
          pool = restored;
        }
      }
      if (pool != null) {
        return Success(pool
            .where((p) => p.category == category && p.id != excludeId)
            .take(limit)
            .toList());
      }
      return Failure(AppError('Failed to load related products',
          cause: e, code: kFailureLoad));
    }
  }

  @override
  Product? findProductById(String id) {
    // O(1) map lookup over the cache populated by fetchProducts.
    final hit = _cache.findById(id);
    if (hit != null) return hit;
    // Cache miss — this should not happen in normal flow because
    // fetchProducts() is always called first. Return null so the
    // hydration path can skip the missing product gracefully.
    return null;
  }

  /// Fetches currently active flash sales via `get_active_flash_sales` RPC.
  ///
  /// Rows are mapped via [FlashSaleCodec.fromRow]; rows without a usable
  /// `product_id` are skipped and transport errors fail closed to [Failure]
  /// (the cubit treats flash sales as non-critical and keeps the catalog).
  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() =>
      Result.guard(() async {
        final value = await _client.rpc('get_active_flash_sales');
        final rows = (value is List ? value : const <dynamic>[])
            .whereType<Map<String, dynamic>>();
        return rows.map(FlashSaleCodec.fromRow).whereType<FlashSale>().toList();
      }, 'Failed to load flash sales', code: kFailureLoad);

  @override
  List<String> get defaultCategories => defaultCatalogCategories;
}
