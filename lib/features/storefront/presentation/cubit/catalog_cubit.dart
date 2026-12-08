import 'dart:async';

import 'package:bloc/bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/entities/product.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/services/connectivity_gate.dart';
import '../../../../shared/utils/app_durations.dart';
import '../../domain/entities/catalog_filters.dart';
import '../../domain/entities/catalog_page.dart';
import '../../domain/entities/flash_sale.dart';
import '../../domain/repositories/catalog_repository.dart';
import 'catalog_filter_controller.dart';
import 'catalog_state.dart';
import 'flash_sale_ticker.dart';

export '../../domain/entities/catalog_filters.dart'
    show CatalogFilters, CatalogSort, CatalogPriceBounds;

/// Re-exported for backward compatibility: every consumer (pages, tests)
/// historically imported [CatalogState]/[CatalogStatus] from this file.
export 'catalog_state.dart';

final class CatalogCubit extends Cubit<CatalogState> {
  /// Flash-sale list refresh cadence. Named so tests can reference the
  /// contract instead of re-typing the literal (audit 2026-09-21).
  static const flashPollInterval = Duration(seconds: 60);

  /// Keyset page size. Small enough that the first paint is quick, large
  /// enough that a phone grid gets several scrollfuls per request.
  static const pageSize = 24;

  CatalogCubit(
    this._repository, {
    DateTime Function()? now,
    this.gate,
    CatalogPagingRepository? paging,
    CatalogFacetsRepository? facets,
    int? pageSize,
  })  : _pageSize = pageSize ?? CatalogCubit.pageSize,
        _now = now ?? DateTime.now,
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
    // Countdown ticking lives in FlashSaleTicker (server-driven); the
    // legacy 1Hz saleSeconds timer was removed (audit P4) — nothing
    // consumed it and it rebuilt memo caches every second.
    _flashTicker = FlashSaleTicker(now: _now);
  }

  final CatalogRepository _repository;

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

  /// Injectable clock so the flash countdown is testable deterministically.
  final DateTime Function() _now;
  late final FlashSaleTicker _flashTicker;
  Timer? _queryDebounce;

  /// Pure filter computation (Task 5.10). No state, no emits, no I/O.
  final CatalogFilterController _filterController =
      const CatalogFilterController();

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

  /// Search-suggestion generation: a slow response for an older query can
  /// never overwrite the newest suggestion list.
  int _suggestionGeneration = 0;

  /// Facet generation: a slow facet response for an older filter set can
  /// never overwrite the newest values (same contract as suggestions).
  int _facetsGeneration = 0;

  /// Countdown ticks (audit P3): 1Hz remaining values on a dedicated
  /// broadcast stream instead of `CatalogState` — ticks never change
  /// state equality, so no catalog listener ever rebuilds from them.
  final _flashCountdown = StreamController<Duration>.broadcast();

  /// Live flash-sale countdown; single-value events once per second.
  /// Emits the initial remaining value immediately on
  /// [startFlashSale], clamps at `Duration.zero`, and closes with the
  /// cubit. HomePage passes this stream into its flash-sale section;
  /// ticks stay off [CatalogState] so they never pollute state equality.
  Stream<Duration> get flashCountdown => _flashCountdown.stream;

  /// Widget-owned 60s flash poll moved here (audit Task 8a): the poll
  /// now survives page navigation and dies with the cubit, instead of
  /// being recreated/disposed on every HomePage mount. Interval and
  /// fire-and-forget semantics unchanged.
  Timer? _flashPollTimer;

  /// Flash sales load once at app start; the 60s poll owns refreshes.
  /// Filter/search reloads must not re-fetch or restart the poll.
  bool _flashStarted = false;

  /// Single-flight guard for [loadFlashSales] (T5): poll ticks and page
  /// retries join the running request instead of stacking duplicates.
  Future<void>? _flashLoadInFlight;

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

  Future<Result<List<String>>> _fetchSuggestions(String query) {
    final paging = _paging;
    if (paging != null) return paging.fetchSearchSuggestions(query);
    return _repository.fetchSearchSuggestions(query);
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
        filters: state.filters,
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
      _fetchPage(filters: state.filters, limit: _pageSize)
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
        // Flash sales load once at app start; the poll owns later refreshes.
        // Filter/search reloads must not restart it (and must not leave a
        // pending poll timer in a widget test).
        if (startFlash && !_flashStarted) {
          _flashStarted = true;
          unawaited(loadFlashSales());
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
      filters: state.filters,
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
  void applyFilters(CatalogFilters filters) {
    if (filters == state.filters) return;
    _queryDebounce?.cancel();
    // Drop the previous filter set's facets immediately; stale bounds must
    // not drive the slider while the new facet request is in flight.
    // totalPages resets with them so the old filter's page count cannot
    // clamp the new result set.
    emit(state.copyWith(filters: filters, clearFacets: true, totalPages: 0));
    unawaited(loadFirstPage());
  }

  Future<void> _loadFacets() async {
    final repository = _facets;
    if (repository == null) return;
    final generation = ++_facetsGeneration;
    final filters = state.filters;
    final result = await repository.fetchCatalogFacets(filters: filters);
    if (isClosed || generation != _facetsGeneration) return;
    result.when(
      success: (facets) => emit(state.copyWith(
        facets: facets,
        totalPages: facets.total == 0 ? 0 : (facets.total / _pageSize).ceil(),
      )),
      // Pre-085 or offline: clear so the UI derives from the loaded pages.
      failure: (_) => emit(state.copyWith(clearFacets: true, totalPages: 0)),
    );
  }

  Future<void> _loadSuggestions(String query) async {
    final generation = ++_suggestionGeneration;
    if (query.isEmpty) {
      if (state.suggestions.isNotEmpty) {
        emit(state.copyWith(suggestions: const []));
      }
      return;
    }
    final result = await _fetchSuggestions(query);
    if (isClosed || generation != _suggestionGeneration) return;
    result.when(
      success: (suggestions) => emit(state.copyWith(suggestions: suggestions)),
      failure: (_) {
        // RPC not applied / offline: the page falls back to its local
        // name matcher. Never surface a suggestion failure.
        if (state.suggestions.isNotEmpty) {
          emit(state.copyWith(suggestions: const []));
        }
      },
    );
  }

  /// Loads active flash sales from the repository and binds the countdown.
  ///
  /// Calls [_repository.getActiveFlashSales] and emits [state.flashSales].
  /// When the first sale carries an [FlashSale.endsAt], it drives
  /// [startFlashSale] so ticks flow on [flashCountdown]. When the sales
  /// list empties on a refresh, the ticker is cancelled (Task 11 gating)
  /// so it never ticks while [CatalogState.flashSales] is empty. Failures
  /// are swallowed so catalog loading never regresses to error due to a
  /// flash-sale fetch issue.
  ///
  /// Also owns the 60s refresh poll (moved from HomePage, audit Task 8a):
  /// [loadFlashSales] is the entry point both for the initial load and
  /// for the periodic tick, and [_flashPollTimer] starts on the first
  /// call and is cancelled in [close].
  Future<void> loadFlashSales() {
    // T5 ownership: the cubit is the single owner of the startup fetch.
    // A concurrent caller (poll tick, retry, page) joins the in-flight
    // future instead of issuing a duplicate request.
    final inFlight = _flashLoadInFlight;
    if (inFlight != null) return inFlight;
    final future = _loadFlashSalesOnce().whenComplete(() {
      _flashLoadInFlight = null;
    });
    _flashLoadInFlight = future;
    return future;
  }

  Future<void> _loadFlashSalesOnce() async {
    if (isClosed) return;
    // Start the poll once — subsequent calls are refreshes driven by
    // the poll itself (or explicit retry paths) and must not stack
    // additional timers.
    _flashPollTimer ??= Timer.periodic(
      flashPollInterval,
      (_) {
        // Fire-and-forget: a tick is a refresh, not a state machine
        // transition; loadFlashSales already guards empty/failed loads.
        unawaited(loadFlashSales());
      },
    );
    final result = await _repository.getActiveFlashSales();
    if (isClosed) return;
    result.when(
      success: (sales) {
        // The first sale's product may sit beyond the loaded keyset pages
        // (the old client had the full catalog in memory). Resolve it by id
        // once, not on every poll.
        if (sales.isNotEmpty) {
          final first = sales.first;
          if (state.flashProduct?.id != first.productId) {
            unawaited(_resolveFlashProduct(first.productId));
          }
        }
        // Deep-equal polls emit nothing: the 60s refresh otherwise
        // rebuilds every flash listener (and restarts the ticker) even
        // when the server returned an identical list.
        if (_flashSalesEqual(sales, state.flashSales)) return;
        emit(state.copyWith(
          flashSales: sales,
          clearFlashProduct: sales.isEmpty,
        ));
        if (sales.isNotEmpty) {
          final endsAt = sales.first.endsAt;
          if (endsAt != null) startFlashSale(end: endsAt);
        } else {
          // Ticker gating (audit Task 11): the sales list emptied on
          // refresh — stop the countdown so the 1Hz ticker stays silent
          // while flashSales is empty. The cubit owns ticker lifecycle
          // (see flash_sale_ticker.dart).
          _flashTicker.cancel();
        }
      },
      failure: (_) {
        // Swallow — flash sales are non-critical.
      },
    );
  }

  /// Draft setter: the page commits with [applyFilters]. Kept emit-only so
  /// existing filter-sheet tests pin the old single-emission contract.
  void select(String category) => emit(state.copyWith(
      filters: _filterController.withCategory(state.filters, category)));

  /// Live search with a 300ms debounce. The query change resets the
  /// cursor and loads a fresh server page; suggestions are fetched with
  /// their own generation guard so a stale response cannot overwrite a
  /// newer query. The text field itself is controller-driven.
  void updateQuery(String query) {
    _queryDebounce?.cancel();
    _queryDebounce = Timer(AppDurations.searchDebounce, () {
      if (isClosed) return;
      final trimmed = query.trim();
      final recents = trimmed.isEmpty
          ? state.recentQueries
          : [trimmed, ...state.recentQueries.where((r) => r != trimmed)]
              .take(5)
              .toList();
      emit(state.copyWith(
        filters: _filterController.withQuery(state.filters, query),
        recentQueries: recents,
      ));
      unawaited(loadFirstPage());
      unawaited(_loadSuggestions(trimmed));
    });
  }

  void selectSort(CatalogSort sort) => emit(
      state.copyWith(filters: _filterController.withSort(state.filters, sort)));

  void setColorFilter(String color) => emit(state.copyWith(
      filters: _filterController.withColorFilter(state.filters, color)));

  void setPriceRange(Money min, Money max) => emit(state.copyWith(
      filters: _filterController.withPriceRange(state.filters, min, max)));

  /// Attribute-finder facets (Batch 3 #4). Draft setters; the filter sheet
  /// commits the whole set once through [applyFilters].
  void setFabricWeight(FabricWeight weight) => emit(state.copyWith(
      filters: _filterController.withFabricWeight(state.filters, weight)));

  void setFabricWidth(FabricWidth width) => emit(state.copyWith(
      filters: _filterController.withFabricWidth(state.filters, width)));

  void setFabricKeyword(String keyword) => emit(state.copyWith(
      filters: _filterController.withFabricKeyword(state.filters, keyword)));

  void setInStockOnly(bool value) => emit(state.copyWith(
      filters: _filterController.withInStockOnly(state.filters, value)));

  void setSellByLengthOnly(bool value) => emit(state.copyWith(
      filters: _filterController.withSellByLengthOnly(state.filters, value)));

  void setMinRating(double value) => emit(state.copyWith(
      filters: _filterController.withMinRating(state.filters, value)));

  void clearFabricFilters() => emit(state.copyWith(
      filters: _filterController.clearedFabricFilters(state.filters)));

  /// Remnants only (Batch 3 #3).
  void setRemnantsOnly(bool value) => emit(state.copyWith(
      filters: _filterController.withRemnantsOnly(state.filters, value)));

  /// Draft reset. Pages that need a server reload call [applyFilters].
  void clearFilters() {
    _queryDebounce?.cancel();
    emit(state.copyWith(filters: _filterController.cleared()));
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

  Future<void> _resolveFlashProduct(String id) async {
    final cached = state.findProductById(id);
    if (cached != null) {
      if (state.flashProduct?.id != id) {
        emit(state.copyWith(flashProduct: cached));
      }
      return;
    }
    try {
      final result = await _repository.fetchProductById(id);
      if (isClosed || state.flashProduct?.id == id) return;
      result.when(
        success: (product) => emit(state.copyWith(flashProduct: product)),
        failure: (_) {
          // Non-critical: home falls back to the first visible card.
        },
      );
    } catch (_) {
      // Flash-sale decoration must never break the catalog load.
    }
  }

  void carousel(int index) => emit(state.copyWith(carouselIndex: index));

  /// Starts the flash-sale countdown ending at [end].
  ///
  /// Delegates ticking to [FlashSaleTicker]; remaining values stream on
  /// [flashCountdown] (audit P3 — state equality is never touched).
  void startFlashSale({required DateTime end}) {
    _flashTicker.start(end, onTick: _flashCountdown.add);
  }

  @override
  Future<void> close() {
    _flashTicker.cancel();
    _queryDebounce?.cancel();
    _flashPollTimer?.cancel();
    unawaited(_flashCountdown.close());
    return super.close();
  }

  void deleteRecentQuery(String q) {
    emit(state.copyWith(
        recentQueries: state.recentQueries.where((r) => r != q).toList()));
  }

  /// Element-wise equality for flash polls (covers the empty==empty case
  /// too). [FlashSale] is value-compared, so identical server payloads
  /// decode to equal lists.
  bool _flashSalesEqual(List<FlashSale> a, List<FlashSale> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
