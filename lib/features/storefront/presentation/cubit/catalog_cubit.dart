import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/entities/product.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/services/connectivity_gate.dart';
import '../../../../shared/utils/app_durations.dart';
import '../../domain/entities/catalog_filters.dart';
import '../../domain/entities/catalog_page.dart';
import '../../domain/repositories/catalog_repository.dart';
import 'catalog_filters_cubit.dart';
import 'catalog_search_suggestions_cubit.dart';
import 'catalog_state.dart';
import 'flash_sale_cubit.dart';

export '../../domain/entities/catalog_filters.dart'
    show CatalogFilters, CatalogSort, CatalogPriceBounds;

/// Re-exported for backward compatibility: every consumer (pages, tests)
/// historically imported [CatalogState]/[CatalogStatus] from this file.
export 'catalog_filters_cubit.dart' show CatalogFilterChange;
export 'catalog_state.dart';

/// Owner of catalog products and keyset paging.
///
/// The filter draft lives in [filters] ([CatalogFiltersCubit]); this cubit
/// mirrors its values into [CatalogState.filters] for the render pipeline and
/// reads them for every fetch. Flash sales and search suggestions live in
/// their own cubits (`FlashSaleCubit`, `CatalogSearchSuggestionsCubit`).
final class CatalogCubit extends Cubit<CatalogState> {
  /// Keyset page size. Small enough that the first paint is quick, large
  /// enough that a phone grid gets several scrollfuls per request.
  static const pageSize = 24;

  CatalogCubit(
    this._repository, {
    this.gate,
    CatalogPagingRepository? paging,
    CatalogFacetsRepository? facets,
    int? pageSize,
  })  : _pageSize = pageSize ?? CatalogCubit.pageSize,
        _paging = paging ??
            (_repository is CatalogPagingRepository
                ? _repository as CatalogPagingRepository
                : null),
        _facets = facets ??
            (_repository is CatalogFacetsRepository
                ? _repository as CatalogFacetsRepository
                : (paging is CatalogFacetsRepository
                    ? paging as CatalogFacetsRepository
                    : null)),
        super(CatalogState()) {
    filters = CatalogFiltersCubit(onChanged: _onFiltersChanged);
    // Flash sales and search suggestions are separate state machines
    // composed here: the catalog owns their lifetime, they own their
    // behavior. Pages bind to them through this cubit
    // (`catalog.flash`, `catalog.suggestions`).
    flash = FlashSaleCubit(
      _repository,
      findLoadedProduct: (id) => state.findProductById(id),
      fetchProduct: fetchProductById,
    );
    suggestions = CatalogSearchSuggestionsCubit(_repository);
  }

  final CatalogRepository _repository;

  /// Draft/committed filter owner. Widgets bind to it for setter calls; its
  /// values are projected into [CatalogState.filters] synchronously.
  late final CatalogFiltersCubit filters;

  /// Flash-sale polling/state owner (extracted from this cubit).
  late final FlashSaleCubit flash;

  /// Search-suggestion + recent-query owner (extracted from this cubit).
  late final CatalogSearchSuggestionsCubit suggestions;

  /// Instance page size. Defaults to the legacy 24 for HomePage; the catalog
  /// screen switches it to 12 through [setPageSize].
  int _pageSize;
  int get pageSizeInUse => _pageSize;

  /// Keyset pages already fetched, keyed by zero-based page index. Page jumps
  /// reuse these instead of refetching earlier pages.
  final Map<int, List<Product>> _pages = {};

  /// Keyset capability. Null for legacy fakes; the cubit then uses the
  /// [CatalogPaging] extension (first page via `fetchProducts`).
  final CatalogPagingRepository? _paging;

  /// Facet capability (085). Null for legacy fakes; the UI then derives
  /// bounds/colors/counts from the loaded pages.
  final CatalogFacetsRepository? _facets;

  /// App-scoped connectivity truth (Task #8 offline catalog). Optional so
  /// legacy test seams (`CatalogCubit(repo)`) keep compiling with the
  /// default online assumption. When the gate reports offline, [load]
  /// tags [CatalogState.isOffline] so pages can suppress the error
  /// FeedbackView in favour of the offline notice; the repository's
  /// persistent-cache fallback does the actual cache restore.
  final ConnectivityGate? gate;

  Timer? _queryDebounce;

  /// Monotonic token for [load]. A response is applied only while its
  /// generation is still the latest, so two overlapping loads can never
  /// land in reverse order and a stale slow response cannot clobber a
  /// fresher one.
  int _loadGeneration = 0;

  /// Categories are static reference data. Cached on the first successful
  /// read so a debounced search or filter Apply does not re-query them.
  /// Stays null on failure, so the next load retries instead of freezing
  /// the fallback `['All']` into a permanent "valid" cache.
  List<String>? _categoriesCache;

  /// Explicit refresh: drops the cached categories and reloads the page so
  /// an operator-added category becomes visible without a cold start.
  Future<void> refreshCategories() async {
    _categoriesCache = null;
    await loadFirstPage();
  }

  /// Facet generation: a slow facet response for an older filter set can
  /// never overwrite the newest values.
  int _facetsGeneration = 0;

  /// Projects a [CatalogFiltersCubit] change into render state with the
  /// exact emission shape of the legacy in-cubit setter.
  void _onFiltersChanged(CatalogFilters filters, CatalogFilterChange change) {
    if (isClosed) return;
    switch (change) {
      case CatalogFilterChange.draft:
        emit(state.copyWith(filters: filters));
      case CatalogFilterChange.apply:
        // Drop the previous filter set's facets immediately; stale bounds
        // must not drive the slider while the new facet request is in
        // flight.
        emit(state.copyWith(filters: filters, clearFacets: true));
      case CatalogFilterChange.clear:
        _queryDebounce?.cancel();
        emit(state.copyWith(filters: filters));
    }
  }

  Future<void> load() => loadFirstPage(startFlash: true);

  /// Loads the first keyset page for the current filters. Every filter,
  /// sort or search change resets the cursor and calls this method; a
  /// generation token makes a stale response harmless.
  Future<Result<CatalogPage>> _fetchPage({
    required CatalogFilters filters,
    CatalogCursor? cursor,
    required int limit,
  }) {
    final paging = _paging;
    if (paging != null) {
      return paging.fetchCatalogPage(
        filters: filters,
        cursor: cursor,
        limit: limit,
      );
    }
    return _repository.fetchCatalogPage(
      filters: filters,
      cursor: cursor,
      limit: limit,
    );
  }

  /// Switch the page size (the catalog screen uses 12, HomePage keeps 24)
  /// and reload the first page for the new size.
  void setPageSize(int size) {
    if (size <= 0 || size == _pageSize) return;
    _pageSize = size;
    _pages.clear();
    unawaited(loadFirstPage());
  }

  /// Load a zero-based page. Keyset paging has no random access, so earlier
  /// pages are walked with the cursor and cached; the requested page becomes
  /// the visible [CatalogState.allProducts].
  Future<void> loadPage(int target) async {
    if (isClosed || state.status != CatalogStatus.ready) return;
    final total = state.totalPages;
    final page =
        target < 0 ? 0 : (total > 0 && target >= total ? total - 1 : target);
    final cached = _pages[page];
    if (cached != null) {
      emit(state.copyWith(allProducts: cached, pageIndex: page));
      return;
    }
    final generation = _loadGeneration;
    emit(state.copyWith(isLoadingMore: true, loadMoreError: false));
    final loaded = <List<Product>>[];
    CatalogCursor? cursor;
    for (var i = 0; i <= page; i++) {
      final result = await _fetchPage(
        filters: filters.state,
        cursor: cursor,
        limit: _pageSize,
      );
      if (isClosed || generation != _loadGeneration) return;
      final ok = result.when(
        success: (p) {
          loaded.add(p.products);
          cursor = p.nextCursor;
          return true;
        },
        failure: (_) => false,
      );
      if (!ok) {
        emit(state.copyWith(isLoadingMore: false, loadMoreError: true));
        return;
      }
    }
    for (var i = 0; i < loaded.length; i++) {
      _pages[i] = loaded[i];
    }
    emit(state.copyWith(
      allProducts: loaded.last,
      pageIndex: page,
      isLoadingMore: false,
      loadMoreError: false,
    ));
  }

  Future<void> loadFirstPage({bool startFlash = false}) async {
    final generation = ++_loadGeneration;
    _pages.clear();
    // Offline truth is sampled once per load (Task #8): an offline load
    // that succeeds comes from the persistent cache; an offline failure
    // is "cold cache while offline", not a real server error.
    final offline = gate?.current == false;
    emit(state.copyWith(
      status: CatalogStatus.loading,
      isOffline: offline,
      isLoadingMore: false,
      loadMoreError: false,
    ));
    // Parallel fetch: the page and categories are independent queries.
    // Only the first successful category read touches the network.
    late final Result<CatalogPage> pageResult;
    late final Result<List<String>> categoryResult;
    final cachedCategories = _categoriesCache;
    await Future.wait([
      _fetchPage(filters: filters.state, limit: _pageSize)
          .then((r) => pageResult = r),
      cachedCategories != null
          ? Future<Result<List<String>>>.value(Success(cachedCategories))
              .then((r) => categoryResult = r)
          : _repository.fetchCategories().then((r) => categoryResult = r),
    ]);
    // Only the newest load may apply. A superseded load resolving late
    // (out-of-order network) must not overwrite fresher state.
    if (isClosed || generation != _loadGeneration) return;
    pageResult.when(
      success: (page) {
        final cats = categoryResult.when(
          success: (c) {
            _categoriesCache = c;
            return c;
          },
          failure: (_) => <String>['All'],
        );
        emit(state.copyWith(
          status: CatalogStatus.ready,
          allProducts: page.products,
          pageIndex: 0,
          categories: cats,
          isOffline: offline,
          isTruncated: false,
          hasMore: page.hasMore,
          isLoadingMore: false,
          loadMoreError: false,
          nextCursor: page.nextCursor,
          clearNextCursor: page.nextCursor == null,
        ));
        // Flash sales load once at app start; the poll owns later
        // refreshes. Filter/search reloads must not restart it.
        if (startFlash) {
          unawaited(flash.start());
        }
        // 085: refresh server facets for this filter set. Fire-and-forget:
        // a missing RPC falls back to page-derived values, never an error.
        unawaited(_loadFacets());
      },
      failure: (_) => emit(state.copyWith(
        status: CatalogStatus.error,
        isOffline: offline,
        isLoadingMore: false,
      )),
    );
  }

  /// Appends the next keyset page. A failure keeps the loaded pages and
  /// exposes a footer retry; it never replaces the grid with an error.
  Future<void> loadMore() async {
    if (isClosed ||
        state.status != CatalogStatus.ready ||
        !state.hasMore ||
        state.isLoadingMore ||
        state.loadMoreError) {
      // A failed page stays failed until the user asks again. Scroll
      // notifications are not retries: without this guard, jitter in the
      // prefetch zone reissues the page-ids + rows RPC pair on every event.
      return;
    }
    final cursor = state.nextCursor;
    if (cursor == null) return;
    final generation = _loadGeneration;
    emit(state.copyWith(isLoadingMore: true, loadMoreError: false));
    final result = await _fetchPage(
      filters: filters.state,
      cursor: cursor,
      limit: _pageSize,
    );
    if (isClosed || generation != _loadGeneration) return;
    result.when(
      success: (page) {
        final existing = {for (final p in state.allProducts) p.id};
        final additions =
            page.products.where((p) => !existing.contains(p.id)).toList();
        emit(state.copyWith(
          appendProducts: additions,
          hasMore: page.hasMore,
          isLoadingMore: false,
          loadMoreError: false,
          nextCursor: page.nextCursor,
          clearNextCursor: page.nextCursor == null,
        ));
      },
      failure: (_) => emit(state.copyWith(
        isLoadingMore: false,
        loadMoreError: true,
      )),
    );
  }

  /// Explicit user-triggered retry after a failed page fetch. There is no
  /// automatic retry and no backoff loop: the footer button is the only
  /// path that clears [CatalogState.loadMoreError] and reissues the fetch.
  Future<void> retryLoadMore() async {
    if (isClosed || state.status != CatalogStatus.ready) return;
    if (!state.loadMoreError || state.isLoadingMore) return;
    emit(state.copyWith(loadMoreError: false));
    await loadMore();
  }

  /// Commits a full filter set and resets the cursor. The filter sheet
  /// calls this once on Apply, so ten field changes are one request, not
  /// ten.
  void applyFilters(CatalogFilters next) {
    if (next == filters.state) return;
    _queryDebounce?.cancel();
    filters.apply(next);
    unawaited(loadFirstPage());
  }

  Future<void> _loadFacets() async {
    final repository = _facets;
    if (repository == null) return;
    final generation = ++_facetsGeneration;
    final current = filters.state;
    final result = await repository.fetchCatalogFacets(filters: current);
    if (isClosed || generation != _facetsGeneration) return;
    result.when(
      success: (facets) => emit(state.copyWith(
        facets: facets,
        totalPages: facets.total == 0 ? 0 : (facets.total / _pageSize).ceil(),
      )),
      // Pre-085 or offline: clear so the UI derives from the loaded pages.
      failure: (_) => emit(state.copyWith(clearFacets: true)),
    );
  }

  /// Live search with a 300ms debounce. The query change resets the cursor
  /// and loads a fresh server page; suggestion fetching is owned by
  /// `CatalogSearchSuggestionsCubit` (fed by the same text field).
  void updateQuery(String query) {
    _queryDebounce?.cancel();
    _queryDebounce = Timer(AppDurations.searchDebounce, () {
      if (isClosed) return;
      filters.setQuery(query);
      unawaited(loadFirstPage());
    });
  }

  /// Resolves one product by id, using the loaded pages first. Exposed for
  /// wishlist hydration, which can contain ids outside the current pages.
  Future<Product?> fetchProductById(String id) async {
    final cached = state.findProductById(id);
    if (cached != null) return cached;
    final result = await _repository.fetchProductById(id);
    return result.when(success: (product) => product, failure: (_) => null);
  }

  /// Resolves many ids in one repository read (loaded pages first). Exposed
  /// for wishlist hydration so off-page ids cost one query, not N.
  Future<List<Product>> fetchProductsByIds(Iterable<String> ids) async {
    final found = <Product>[];
    final missing = <String>[];
    for (final id in ids) {
      final cached = state.findProductById(id);
      if (cached != null) {
        found.add(cached);
      } else {
        missing.add(id);
      }
    }
    if (missing.isEmpty) return found;
    final result = await _repository.fetchProductsByIds(missing);
    return result.when(
      success: (products) => [...found, ...products],
      failure: (_) => found,
    );
  }

  void carousel(int index) => emit(state.copyWith(carouselIndex: index));

  @override
  Future<void> close() {
    _queryDebounce?.cancel();
    unawaited(filters.close());
    unawaited(flash.close());
    unawaited(suggestions.close());
    return super.close();
  }
}
