import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/money.dart';
import '../../../core/entities/product.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/extensions/iterable_x.dart';
import '../../../shared/services/storage_service.dart';
import '../domain/entities/catalog_facets.dart';
import '../domain/entities/catalog_filters.dart';
import '../domain/entities/catalog_page.dart';
import '../domain/entities/flash_sale.dart';
import '../domain/repositories/catalog_repository.dart';
import 'catalog_page_fetch.dart' as page_fetch;
import 'catalog_persistent_cache.dart';
import 'product_mapper.dart';

/// Supabase-backed catalog repository.
///
/// Fetches products, categories, and variants from the database so that
/// [Product.id] is always a real UUID — required by the server-side
/// `create_checkout_order` RPC which casts `product_id` to `UUID`.
///
/// Maintains both an in-memory cache (for synchronous [findProductById])
/// and a persistent SharedPreferences cache (for offline fallback when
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

  /// In-memory cache of the full product list so that [findProductById]
  /// is synchronous (required by the hydration path that restores the
  /// cart from SharedPreferences without awaiting a network call).
  List<Product>? _cache;

  /// Id → Product index over [_cache] so [findProductById] is O(1) instead
  /// of a linear scan per cart line during hydration. Rebuilt — never
  /// mutated in place — by [_setCache], the single choke point for cache
  /// writes (network fetch, offline restore, and the test helper all
  /// route through it, so the map can never drift from the list).
  final Map<String, Product> _productsById = {};

  /// Timestamp of the last successful [fetchProducts] call. Used with
  /// [_cacheTTL] to invalidate stale data.
  DateTime? _cacheTimestamp;

  /// How long the in-memory catalog cache is considered fresh.
  static const _cacheTTL = Duration(minutes: 5);

  /// Per-query page cache. The key includes every filter, sort, search term,
  /// cursor and limit, so a page can never be served for a different query.
  final Map<String, ({CatalogPage page, DateTime at})> _pageCache = {};

  /// Facet cache keyed by the full filter signature (085).
  final Map<String, ({CatalogFacets facets, DateTime at})> _facetsCache = {};

  String _pageKey(CatalogFilters filters, CatalogCursor? cursor, int limit) => [
        filters.category,
        filters.query.trim().toLowerCase(),
        filters.sort.name,
        filters.colorFilter,
        filters.priceMin.minorUnits,
        filters.priceMax.minorUnits,
        filters.weight.name,
        filters.width.name,
        filters.fabricKeyword.trim().toLowerCase(),
        filters.inStockOnly,
        filters.sellByLengthOnly,
        filters.minRating,
        filters.remnantsOnly,
        cursor?.id ?? '',
        cursor?.name ?? '',
        cursor?.priceMinorUnits ?? '',
        cursor?.createdAt?.toIso8601String() ?? '',
        limit,
      ].join('|');

  static String _sortValue(CatalogSort sort) => switch (sort) {
        CatalogSort.featured => 'featured',
        CatalogSort.priceLowToHigh => 'price_asc',
        CatalogSort.priceHighToLow => 'price_desc',
        CatalogSort.name => 'name',
        CatalogSort.newest => 'newest',
      };

  /// Filter-only RPC parameter mapping (shared by pages and facets so the
  /// two calls can never send different filter semantics).
  @visibleForTesting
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

  /// RPC parameter mapping, extracted so cursor/sort math is unit-testable
  /// without a live Postgrest chain.
  @visibleForTesting
  static Map<String, dynamic> catalogPageParams({
    required CatalogFilters filters,
    CatalogCursor? cursor,
    int limit = 24,
  }) =>
      {
        ...catalogFacetsParams(filters: filters),
        'p_sort': _sortValue(filters.sort),
        'p_cursor_name': cursor?.name,
        'p_cursor_price': cursor?.priceMinorUnits,
        'p_cursor_created': cursor?.createdAt?.toIso8601String(),
        'p_cursor_id': cursor?.id,
        'p_limit': limit,
      };

  /// Default page size for [fetchProducts].
  ///
  /// KNOWN CEILING: search, category/color/price filtering and sorting all
  /// run client-side over the fetched page (`CatalogState.visible`), so any
  /// product beyond this bound is invisible to the storefront UI — an
  /// unbounded catalog is silently truncated. The value is large enough for
  /// the seeded catalog and the full-page case is logged as a truncation
  /// signal; raising it or moving search server-side is the owner's call
  /// (see `docs/perf-budget.md`).
  static const kCatalogPageSize = 100;

  /// Whether the last [fetchProducts] hit the page bound.
  ///
  /// Set on every network fetch from [fetchCatalogPage]; preserved across
  /// cache-fresh short-circuits so the UI banner survives TTL hits.
  /// Surfaced to [CatalogState.isTruncated] by the cubit.
  bool lastPageTruncated = false;

  /// Whether the cached data is still within the TTL window.
  bool get _cacheIsFresh =>
      _cache != null &&
      _cacheTimestamp != null &&
      DateTime.now().difference(_cacheTimestamp!) < _cacheTTL;

  /// Atomically replaces the in-memory cache and rebuilds the id index.
  /// If [products] contains duplicate ids the last entry wins.
  void _setCache(List<Product> products) {
    _cache = products;
    _cacheTimestamp = DateTime.now();
    _productsById
      ..clear()
      ..addEntries(products.map((p) => MapEntry(p.id, p)));
    _pageCache.clear();
    _facetsCache.clear();
  }

  /// Adds products learned from a later page or an id lookup to the offline
  /// snapshot without replacing the current UI page or its cache entries.
  ///
  /// The id index is the synchronous hydration path, so it must know every
  /// product the app has seen, not just the first keyset page. The persisted
  /// snapshot grows with browsing instead of being reset to page one.
  void _rememberProducts(List<Product> products, {bool persist = false}) {
    if (products.isEmpty) return;
    final additions = <Product>[];
    for (final product in products) {
      if (_productsById.containsKey(product.id)) continue;
      _productsById[product.id] = product;
      additions.add(product);
    }
    if (additions.isEmpty) return;
    final base = _cache;
    if (base == null) {
      if (persist) unawaited(persistCatalogCache(_preferences, additions));
      return;
    }
    _cache = [...base, ...additions];
    if (persist) unawaited(persistCatalogCache(_preferences, _cache!));
  }

  /// Loads the active product catalog.
  ///
  /// The network query is bounded to [limit] rows (audit Task 11) so a
  /// large table cannot stall the cold start — default [kCatalogPageSize].
  /// `.order('name')` is kept so the bounded page is deterministic, the
  /// offline-restore path is untouched (it reads the persistent cache, not
  /// the DB), and hitting the bound logs a truncation warning because all
  /// client-side search/filter/sort operate on this page only.
  @override
  Future<Result<List<Product>>> fetchProducts(
      {int limit = kCatalogPageSize}) async {
    // Return cached data if still fresh — avoids redundant network calls
    // while keeping the in-memory cache warm for synchronous findProductById.
    if (_cacheIsFresh) return Success(_cache!);

    try {
      // Single query with embedded variant + image relations (see
      // [fetchCatalogPage]); the offline-restore path is untouched (it
      // reads the persistent cache, not the DB).
      final page = await page_fetch.fetchCatalogPage(
        client: _client,
        storageService: _storageService,
        productSelect: ProductCodec.productSelect,
        limit: limit,
      );
      final result = page.products;
      lastPageTruncated = page.truncated;
      _setCache(result);

      // Persist to SharedPreferences for offline fallback.
      unawaited(persistCatalogCache(_preferences, result));

      return Success(result);
    } on Exception catch (e) {
      // On network failure, try persistent cache first (survives app restart),
      // then fall back to in-memory cache (same session only).
      final persistentCache = await restoreCatalogCache(_preferences);
      if (persistentCache != null) {
        _setCache(persistentCache);
        return Success(persistentCache);
      }
      final stale = _cache;
      if (stale != null) return Success(stale);
      return Failure(
          AppError('Failed to load products', cause: e, code: kFailureLoad));
    }
  }

  /// Keyset page query. The RPC does the filtering/sorting and returns
  /// ids plus the sort values; this method fetches the full product rows
  /// (variants/images) for those ids and preserves the server order.
  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async {
    final key = _pageKey(filters, cursor, limit);
    // Remove-then-reinsert on a hit keeps the eviction order LRU: a Dart
    // Map preserves insertion order, so a hot early page is not evicted
    // first just because it was loaded first.
    final cachedPage = _pageCache.remove(key);
    if (cachedPage != null &&
        DateTime.now().difference(cachedPage.at) < _cacheTTL) {
      _pageCache[key] = cachedPage;
      return Success(cachedPage.page);
    }

    Result<CatalogPage>? pageResult;
    try {
      final value = await _client.rpc(
        'catalog_page_ids',
        params: catalogPageParams(
          filters: filters,
          cursor: cursor,
          limit: limit,
        ),
      );
      final rows = (value is List ? value : const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (rows.isEmpty) {
        const empty = CatalogPage(products: <Product>[], hasMore: false);
        _pageCache[key] = (page: empty, at: DateTime.now());
        return const Success(empty);
      }

      final hasMore = rows.length > limit;
      final pageRows = hasMore ? rows.take(limit).toList() : rows;
      final ids = pageRows
          .map((row) => safeString(row, 'id'))
          .where((id) => id.isNotEmpty)
          .toList();
      final productsResult = await fetchProductsByIds(ids);
      pageResult = productsResult.when<Result<CatalogPage>>(
        failure: Failure.new,
        success: (products) {
          final rowById = {
            for (final row in pageRows) safeString(row, 'id'): row,
          };
          final cursorRow = products.isEmpty
              ? pageRows.last
              : (rowById[products.last.id] ?? pageRows.last);
          final nextCursor = hasMore ? _cursorFromRow(cursorRow) : null;
          final page = CatalogPage(
            products: products.take(limit).toList(),
            hasMore: hasMore,
            nextCursor: nextCursor,
          );
          // Only the unfiltered first page is the offline snapshot.
          if (filters == const CatalogFilters() && cursor == null) {
            lastPageTruncated = hasMore;
            // _setCache clears the query cache; write this page after it.
            _setCache(page.products);
            unawaited(persistCatalogCache(_preferences, page.products));
          }
          _pageCache[key] = (page: page, at: DateTime.now());
          // Evict the oldest entry, never the whole cache: clearing would
          // refetch pages the user is still paging through.
          if (_pageCache.length > 20) _pageCache.remove(_pageCache.keys.first);
          return Success(page);
        },
      );
    } on Exception catch (e) {
      if (filters == const CatalogFilters() && cursor == null) {
        final persistent = await restoreCatalogCache(_preferences);
        if (persistent != null) {
          _setCache(persistent);
          return Success(CatalogPage(products: persistent, hasMore: false));
        }
        final stale = _cache;
        if (stale != null) {
          return Success(CatalogPage(products: stale, hasMore: false));
        }
      }
      // Pre-migration / RPC-unavailable fallback: the old bounded query
      // still renders the first page (and the client-side visible filter
      // applies the active facets), so the storefront does not hard-fail
      // before 083 is applied. loadMore intentionally still fails: there
      // is no cursor without the RPC.
      if (cursor == null) {
        Result<CatalogPage>? fallbackResult;
        try {
          final legacy = await fetchProducts();
          fallbackResult = legacy.when<Result<CatalogPage>>(
            success: (products) => Success(CatalogPage(
              products: products.take(limit).toList(),
              hasMore: false,
            )),
            failure: Failure.new,
          );
        } catch (_) {
          // fall through to the failure below
        }
        if (fallbackResult != null) return fallbackResult;
      }
      return Failure(AppError('Failed to load catalog page',
          cause: e, code: kFailureLoad));
    }
    return pageResult;
  }

  CatalogCursor? _cursorFromRow(Map<String, dynamic> row) {
    final id = safeString(row, 'id');
    if (id.isEmpty) return null;
    final createdAtRaw = safeString(row, 'created_at');
    return CatalogCursor(
      id: id,
      name: safeString(row, 'name'),
      priceMinorUnits: safeInt(row, 'base_price'),
      createdAt: createdAtRaw.isEmpty ? null : DateTime.tryParse(createdAtRaw),
    );
  }

  @override
  Future<Result<List<Product>>> fetchProductsByIds(Iterable<String> ids) async {
    final orderedIds = ids.toList();
    if (orderedIds.isEmpty) return const Success(<Product>[]);

    final cached = <String, Product>{};
    final missing = <String>[];
    for (final id in orderedIds) {
      final hit = _productsById[id];
      if (hit != null) {
        cached[id] = hit;
      } else {
        missing.add(id);
      }
    }
    if (missing.isEmpty) {
      return Success(orderedIds.map((id) => cached[id]!).toList());
    }

    try {
      final rows = await _client
          .from('products')
          .select(ProductCodec.productSelect)
          .inFilter('id', missing);
      final fetched = ProductCodec.listFromRows(
        rows,
        storageService: _storageService,
      );
      for (final product in fetched) {
        cached[product.id] = product;
      }
      // Keep the synchronous index and the offline snapshot in step with
      // what was actually fetched. During the first-page fetch `_cache` is
      // still null and `_setCache` will persist the page itself.
      _rememberProducts(fetched, persist: _cache != null);
      return Success(
          orderedIds.map((id) => cached[id]).whereType<Product>().toList());
    } on Exception catch (e) {
      // Partial cache beats an empty cart/wishlist on a flaky network.
      if (cached.isNotEmpty) {
        return Success(
            orderedIds.map((id) => cached[id]).whereType<Product>().toList());
      }
      return Failure(AppError('Failed to load products by id',
          cause: e, code: kFailureLoad));
    }
  }

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) =>
      Result.guard(() async {
        final value = await _client.rpc('search_suggestions', params: {
          'q': query,
          'lim': limit,
        });
        return (value is List ? value : const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map((row) => safeString(row, 'name'))
            .where((name) => name.isNotEmpty)
            .toList();
      }, 'Failed to load search suggestions', code: kFailureLoad);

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
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTTL) {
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
      _facetsCache[key] = (facets: facets, at: DateTime.now());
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
    final cached = _productsById[id];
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
      _rememberProducts([product], persist: true);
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
        _setCache(restored);
        final hit = _productsById[id];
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
      var pool = _cache;
      if (pool == null) {
        final restored = await restoreCatalogCache(_preferences);
        if (restored != null) {
          _setCache(restored);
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
    final hit = _productsById[id];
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

  // ─── Testing helpers ──────────────────────────────────────

  @visibleForTesting
  Future<void> persistCacheForTest(List<Product> products) =>
      persistCatalogCache(_preferences, products);

  @visibleForTesting
  Future<List<Product>?> restorePersistentCacheForTest() =>
      restoreCatalogCache(_preferences);

  @visibleForTesting
  void setCacheForTest(List<Product> products) => _setCache(products);

  @visibleForTesting
  List<Product>? get cacheForTest => _cache;
}
