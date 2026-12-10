import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/product.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/services/storage_service.dart';
import '../domain/entities/catalog_filters.dart';
import '../domain/entities/catalog_page.dart';
import '../domain/repositories/catalog_repository.dart';
import 'catalog_memory_cache.dart';
import 'catalog_persistent_cache.dart';
import 'product_mapper.dart';
import 'supabase_facets_catalog_repository.dart';

/// Keyset paging, id-batch fetching, and search suggestions for the
/// catalog.
///
/// Extracted from `SupabaseCatalogRepository` (P1-06): owns only the
/// per-query page cache. Entries are stamped with the shared
/// [CatalogMemoryCache.generation] they were filled under, so a wholesale
/// snapshot replacement (the old `_setCache` clearing both query caches)
/// invalidates them exactly as before. The pre-RPC offline fallback still
/// delegates the bounded full fetch to the base repository through
/// [legacyFetchProducts] (injected by the facade composition) so this
/// class never depends on the base implementation directly.
final class SupabasePagingCatalogRepository implements CatalogPagingRepository {
  SupabasePagingCatalogRepository({
    required SupabaseClient client,
    required CatalogMemoryCache cache,
    required StorageService storageService,
    required Future<Result<List<Product>>> Function({int limit})
        legacyFetchProducts,
    SharedPreferences? preferences,
  })  : _client = client,
        _cache = cache,
        _storageService = storageService,
        _legacyFetchProducts = legacyFetchProducts,
        _preferences = preferences;

  final SupabaseClient _client;
  final CatalogMemoryCache _cache;
  final StorageService _storageService;
  final Future<Result<List<Product>>> Function({int limit})
      _legacyFetchProducts;
  final SharedPreferences? _preferences;

  /// Per-query page cache. The key includes every filter, sort, search term,
  /// cursor and limit, so a page can never be served for a different query.
  final Map<String, ({CatalogPage page, DateTime at, int generation})>
      _pageCache = {};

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

  /// RPC parameter mapping, extracted so cursor/sort math is unit-testable
  /// without a live Postgrest chain.
  static Map<String, dynamic> catalogPageParams({
    required CatalogFilters filters,
    CatalogCursor? cursor,
    int limit = 24,
  }) =>
      {
        ...SupabaseFacetsCatalogRepository.catalogFacetsParams(
            filters: filters),
        'p_sort': _sortValue(filters.sort),
        'p_cursor_name': cursor?.name,
        'p_cursor_price': cursor?.priceMinorUnits,
        'p_cursor_created': cursor?.createdAt?.toIso8601String(),
        'p_cursor_id': cursor?.id,
        'p_limit': limit,
      };

  /// Adds fetched products to the shared snapshot (see
  /// [CatalogMemoryCache.rememberProducts]) and persists the result when
  /// [persist] is set — the whole snapshot once one exists, the additions
  /// alone before the first snapshot lands.
  void _remember(List<Product> products, {required bool persist}) {
    final additions = _cache.rememberProducts(products);
    if (!persist || additions.isEmpty) return;
    unawaited(persistCatalogCache(_preferences, _cache.products ?? additions));
  }

  /// Keyset page query. The RPC does the filtering/sorting and returns
  /// ids plus the sort values; the full product rows (variants/images)
  /// for those ids are then fetched preserving the server order.
  ///
  /// Orchestration only (P2-35 split): LRU hit → RPC page → offline /
  /// legacy fallbacks. Each step lives in its own helper below so the
  /// cache, RPC, and fallback policies stay readable — and identical —
  /// in isolation.
  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async {
    final key = _pageKey(filters, cursor, limit);
    final cached = _cachedPage(key);
    if (cached != null) return Success(cached);

    try {
      return await _fetchRpcPage(
        key: key,
        filters: filters,
        cursor: cursor,
        limit: limit,
      );
    } on Exception catch (e) {
      final fallback = await _fallbackPage(
        filters: filters,
        cursor: cursor,
        limit: limit,
      );
      return fallback ??
          Failure(AppError('Failed to load catalog page',
              cause: e, code: kFailureLoad));
    }
  }

  /// LRU hit for [key]: remove-then-reinsert keeps the eviction order
  /// LRU (a Dart Map preserves insertion order, so a hot early page is
  /// not evicted first just because it was loaded first). Stale
  /// generation or expired TTL is a miss. Note the remove happens even
  /// on a miss — a stale entry is dropped here either way.
  CatalogPage? _cachedPage(String key) {
    final cachedPage = _pageCache.remove(key);
    if (cachedPage == null) return null;
    if (cachedPage.generation != _cache.generation ||
        DateTime.now().difference(cachedPage.at) >= CatalogMemoryCache.ttl) {
      return null;
    }
    _pageCache[key] = cachedPage;
    return cachedPage.page;
  }

  /// Stores [page] under [key] stamped with the current generation.
  /// When [evictOldest] is set, evicts the oldest entry past 20 pages —
  /// never the whole cache: clearing would refetch pages the user is
  /// still paging through.
  void _storePage(String key, CatalogPage page, {required bool evictOldest}) {
    _pageCache[key] = (
      page: page,
      at: DateTime.now(),
      generation: _cache.generation,
    );
    if (evictOldest && _pageCache.length > 20) {
      _pageCache.remove(_pageCache.keys.first);
    }
  }

  /// The `catalog_page_ids` RPC round-trip plus id hydration. Throws on
  /// transport errors so [fetchCatalogPage] can run the fallbacks.
  Future<Result<CatalogPage>> _fetchRpcPage({
    required String key,
    required CatalogFilters filters,
    required CatalogCursor? cursor,
    required int limit,
  }) async {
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
      _storePage(key, empty, evictOldest: false);
      return const Success(empty);
    }

    final hasMore = rows.length > limit;
    final pageRows = hasMore ? rows.take(limit).toList() : rows;
    final ids = pageRows
        .map((row) => safeString(row, 'id'))
        .where((id) => id.isNotEmpty)
        .toList();
    final productsResult = await fetchProductsByIds(ids);
    return productsResult.when<Result<CatalogPage>>(
      failure: Failure.new,
      success: (products) => _pageFromProducts(
        key: key,
        filters: filters,
        cursor: cursor,
        limit: limit,
        hasMore: hasMore,
        pageRows: pageRows,
        products: products,
      ),
    );
  }

  /// Builds the page (and its next cursor) from hydrated [products] in
  /// server order, snapshots the unfiltered first page for offline use,
  /// and caches the page with oldest-entry eviction.
  Result<CatalogPage> _pageFromProducts({
    required String key,
    required CatalogFilters filters,
    required CatalogCursor? cursor,
    required int limit,
    required bool hasMore,
    required List<Map<String, dynamic>> pageRows,
    required List<Product> products,
  }) {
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
      _cache.lastPageTruncated = hasMore;
      // setCache bumps the generation; write this page after it.
      _cache.setCache(page.products);
      unawaited(persistCatalogCache(_preferences, page.products));
    }
    _storePage(key, page, evictOldest: true);
    return Success(page);
  }

  /// Offline/legacy fallbacks after the RPC throws; null means no
  /// fallback applies and the caller surfaces the load failure.
  Future<Result<CatalogPage>?> _fallbackPage({
    required CatalogFilters filters,
    required CatalogCursor? cursor,
    required int limit,
  }) async {
    if (filters == const CatalogFilters() && cursor == null) {
      final persistent = await restoreCatalogCache(_preferences);
      if (persistent != null) {
        _cache.setCache(persistent);
        return Success(CatalogPage(products: persistent, hasMore: false));
      }
      final stale = _cache.products;
      if (stale != null) {
        return Success(CatalogPage(products: stale, hasMore: false));
      }
    }
    // Pre-migration / RPC-unavailable fallback: the old bounded query
    // still renders the first page (and the client-side visible filter
    // applies the active facets), so the storefront does not hard-fail
    // before 083 is applied. Cursor pages intentionally still fail:
    // there is no cursor without the RPC.
    if (cursor == null) {
      try {
        final legacy = await _legacyFetchProducts(limit: kCatalogFetchPageSize);
        return legacy.when<Result<CatalogPage>>(
          success: (products) => Success(CatalogPage(
            products: products.take(limit).toList(),
            hasMore: false,
          )),
          failure: Failure.new,
        );
      } catch (_) {
        // fall through to null: the caller returns the load failure
      }
    }
    return null;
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
      final hit = _cache.findById(id);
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
      // what was actually fetched. During the first-page fetch the
      // snapshot is still null and setCache will persist the page itself.
      _remember(fetched, persist: _cache.products != null);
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
}
