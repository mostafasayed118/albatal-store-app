import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/entities/product.dart';
import '../../domain/entities/catalog_facets.dart';
import '../../domain/entities/catalog_filters.dart';
import '../../domain/entities/catalog_page.dart';
import '../../domain/entities/flash_sale.dart';

/// Catalog UI state, split out of `catalog_cubit.dart` (audit P5): the
/// state — with its memoization contract — is one concern, the cubit's
/// timers/repository calls are another.

enum CatalogStatus { initial, loading, ready, error }

/// Immutable catalog UI state with memoized derived views.
///
/// MEMOIZATION CONTRACT: [allProducts] is treated as immutable after
/// construction (the cubit always assigns a freshly built list), so the
/// O(n) derived getters ([visible], [availableColors],
/// [categoryProductCount], price bounds, [productsInCategory]) compute
/// once per state instance and reuse their result afterwards — grid and
/// list builders call them on every frame. Memo fields are deliberately
/// NOT part of [props]; equal states always derive equal views.
///
/// This is why the constructor is no longer `const`: memoization needs
/// a per-instance memos field, and Equatable equality still works because
/// that field is never compared. The field stays `final` (immutable-class
/// contract): [copyWith] shares the memos through the constructor when
/// the stamp still matches (P2-37).
///
/// COUNTDOWN CONTRACT (audit P3): the flash-sale countdown does NOT live
/// in this state. 1Hz ticks never emit a [CatalogState] — they flow
/// through [CatalogCubit.flashCountdown] — so countdown activity can
/// never cause state inequality or rebuilds anywhere.
final class CatalogState extends Equatable {
  CatalogState({
    this.status = CatalogStatus.initial,
    this.allProducts = const [],
    this.categories = const [],
    this.filters = const CatalogFilters(),
    this.carouselIndex = 0,
    this.recentQueries = const [],
    this.flashSales = const [],
    this.isOffline = false,
    this.isTruncated = false,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.loadMoreError = false,
    this.nextCursor,
    this.suggestions = const [],
    this.flashProduct,
    this.facets,
    this.pageIndex = 0,
    this.totalPages = 0,
    CatalogMemos? sharedMemos,
  }) : _memos = sharedMemos ?? CatalogMemos(allProducts, filters);

  final CatalogStatus status;
  final List<Product> allProducts;
  final List<String> categories;
  final CatalogFilters filters;
  final int carouselIndex;
  final List<String> recentQueries;

  /// Snapshot of the connectivity gate at load time (Task #8 offline
  /// catalog). When true the rendered data (on success) came from the
  /// persistent cache, and a [CatalogStatus.error] means "offline with a
  /// cold cache" — pages render a friendly offline notice instead of the
  /// generic error view. The error FeedbackView is reserved for real
  /// (online) failures.
  final bool isOffline;

  /// True when the loaded page hit the repository bound (`kCatalogPageSize`):
  /// client-side search/filter/sort operate over this page only, so the UI
  /// shows a "showing first 100 — refine search" hint instead of silently
  /// omitting products. Set by the cubit from
  /// [CatalogRepository.lastPageTruncated].
  final bool isTruncated;

  /// Active flash sales (T1) — typed domain entities mapped from the
  /// repository; schema knowledge lives in `FlashSaleCodec.fromRow`.
  final List<FlashSale> flashSales;

  /// Whether the next keyset page exists.
  final bool hasMore;

  /// A page request is in flight; the grid stays visible and a footer
  /// spinner renders instead of replacing the list.
  final bool isLoadingMore;

  /// The last page fetch failed; the already-loaded pages stay visible and
  /// the footer offers Retry.
  final bool loadMoreError;

  /// Cursor for the next page; null when [hasMore] is false or the first
  /// page has not resolved.
  final CatalogCursor? nextCursor;

  /// Server-side search suggestions for the current query. Empty means the
  /// page falls back to the local name matcher.
  final List<String> suggestions;

  /// Product resolved for the first active flash sale when it is not in the
  /// loaded pages. Null means the page uses its normal first-visible
  /// fallback.
  final Product? flashProduct;

  /// Server-computed facet values for the current filters (085). Null means
  /// "use the loaded pages" — pre-085, an offline failure, or a repository
  /// without the capability.
  final CatalogFacets? facets;

  /// Zero-based index of the currently rendered catalog page and the total
  /// number of pages derived from the filter-aware facet count.
  final int pageIndex;
  final int totalPages;

  /// Discount label for the first active flash sale (the one the
  /// storefront renders), or the legacy `'-15%'` placeholder when no
  /// sale is active. Derived here — not in `HomePage.build` — so the
  /// fallback lives beside [flashSales] and the page only reads state.
  String get discountLabel => flashSales.isEmpty
      ? '-${FlashSale.defaultDiscountPct}%'
      : '-${flashSales.first.discountPct}%';

  bool get hasActiveFilters => filters.hasActiveFilters;

  // Internal memo cache (see [_m]): a final field, never part of
  // equality. Created per instance, or shared by [copyWith] through the
  // constructor when the stamp still matches (P2-37). The memos object is
  // stamped with this state's (allProducts, filters) pair and its
  // individual views fill in on first use.
  final CatalogMemos _memos;

  CatalogMemos get _m => _memos;

  // ─── Memoized derived views ────────────────────────────────
  // Plain lazy fields + explicit null checks: no clever idioms, the
  // pattern is identical for every getter below.

  /// Fabric color names across the catalog (drives the filter sheet).
  ///
  /// Prefers the curated [Product.colorName] when a row carries one
  /// (AUD-011 was plumbed end-to-end but never consumed — audit 2026-09-21
  /// M-03) and falls back to the variant [Product.colors] set — the
  /// server's per-variant names — not the placeholder [Product.imageColor]
  /// tint, which is a single grey fallback on network-loaded rows and
  /// collapsed every product to one bucket.
  List<String> get availableColors {
    // 085: server facets exclude the colour filter, so the chips keep every
    // colour the current query can yield instead of only the loaded pages.
    final serverFacets = facets;
    if (serverFacets != null && !serverFacets.isEmpty) {
      return serverFacets.colors;
    }
    var cached = _m.availableColors;
    if (cached == null) {
      final colors = <String>{};
      for (final p in allProducts) {
        final named = p.colorName;
        if (named != null && named.isNotEmpty) {
          colors.add(named);
        } else {
          colors.addAll(p.colors);
        }
      }
      cached = colors.toList()..sort();
      _m.availableColors = cached;
    }
    return cached;
  }

  Money get catalogPriceMin {
    final serverFacets = facets;
    if (serverFacets != null && !serverFacets.isEmpty) {
      return serverFacets.minPrice;
    }
    var cached = _m.priceMin;
    if (cached == null) {
      cached = allProducts.isEmpty
          ? Money.zero
          : allProducts.map((p) => p.price).reduce((a, b) => a < b ? a : b);
      _m.priceMin = cached;
    }
    return cached;
  }

  Money get catalogPriceMax {
    final serverFacets = facets;
    if (serverFacets != null && !serverFacets.isEmpty) {
      return serverFacets.maxPrice;
    }
    var cached = _m.priceMax;
    if (cached == null) {
      cached = allProducts.isEmpty
          ? CatalogPriceBounds.unboundedMax
          : allProducts.map((p) => p.price).reduce((a, b) => a > b ? a : b);
      _m.priceMax = cached;
    }
    return cached;
  }

  List<Product> productsInCategory(String category) =>
      _m.byCategory.putIfAbsent(
        category,
        () => allProducts.where((p) => p.category == category).toList(),
      );

  /// Hero-carousel picks: discounted products first (a deal is the
  /// strongest hero story — mirroring the mockup's "20% Off" slide),
  /// then best-rated, capped at three so a fourth dot never appears.
  /// Memoized like the other O(n) derived views; empty catalog → empty
  /// list, so a hero fed solely from this shows nothing (Home falls back
  /// to the evergreen promo slide).
  List<Product> get featuredProducts {
    var cached = _m.featured;
    if (cached == null) {
      final discounted = allProducts.where((p) => p.oldPrice != null).toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      final rest = allProducts.where((p) => p.oldPrice == null).toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      cached = [...discounted, ...rest].take(3).toList();
      _m.featured = cached;
    }
    return cached;
  }

  Map<String, int> get categoryProductCount {
    // 085: server counts exclude the category filter, so every family keeps
    // its full count while one family is selected.
    final serverFacets = facets;
    if (serverFacets != null) return serverFacets.categoryCounts;
    var cached = _m.categoryCount;
    if (cached == null) {
      final map = <String, int>{};
      for (final p in allProducts) {
        map[p.category] = (map[p.category] ?? 0) + 1;
      }
      cached = map;
      _m.categoryCount = cached;
    }
    return cached;
  }

  /// Filtered + sorted product list. Memoized per [CatalogFilters] value —
  /// the filters object is immutable with value equality, so a changed
  /// filter key invalidates the cache and identical filters reuse it.
  ///
  /// Bounded by the repository page ceiling (audit P4): the client only
  /// ever holds one page (`kCatalogPageSize`, 100 rows), so the linear
  /// filter and the O(n log n) sort above run over at most 100 products —
  /// searching or re-sorting can never walk an unbounded table.
  List<Product> get visible {
    final current = filters;
    if (_m.visible == null || _m.visibleKey != current) {
      final filtered = allProducts.where(current.matches).toList();
      switch (current.sort) {
        case CatalogSort.featured:
        case CatalogSort.newest:
          // Server order is authoritative for both: featured is the
          // catalog default order, and newest already reaches the RPC as
          // the `newest` sort (created_at DESC, migration 083). Re-sorting
          // newest by id here would destroy that order.
          break;
        case CatalogSort.priceLowToHigh:
          filtered.sort((a, b) => a.price.compareTo(b.price));
        case CatalogSort.priceHighToLow:
          filtered.sort((a, b) => b.price.compareTo(a.price));
        case CatalogSort.name:
          filtered.sort((a, b) => a.name.compareTo(b.name));
      }
      _m.visible = filtered;
      _m.visibleKey = current;
    }
    return _m.visible!;
  }

  /// O(1) product lookup over [allProducts] by id.
  ///
  /// Backed by a memoized id→product map (built once per state instance,
  /// carried over by [copyWith] when the product list is unchanged), so
  /// flash-sale hero resolution and similar id lookups never pay a linear
  /// scan. Duplicate ids resolve last-wins, matching the repository index.
  Product? findProductById(String id) {
    var cached = _m.byId;
    if (cached == null) {
      cached = {for (final p in allProducts) p.id: p};
      _m.byId = cached;
    }
    return cached[id];
  }

  CatalogState copyWith({
    CatalogStatus? status,
    List<Product>? allProducts,
    List<String>? categories,
    CatalogFilters? filters,
    int? carouselIndex,
    List<String>? recentQueries,
    List<FlashSale>? flashSales,
    bool? isOffline,
    bool? isTruncated,
    bool? hasMore,
    bool? isLoadingMore,
    bool? loadMoreError,
    CatalogCursor? nextCursor,
    bool clearNextCursor = false,
    List<String>? suggestions,
    Product? flashProduct,
    bool clearFlashProduct = false,
    CatalogFacets? facets,
    bool clearFacets = false,
    int? pageIndex,
    int? totalPages,
  }) {
    final resolvedProducts = allProducts ?? this.allProducts;
    final resolvedFilters = filters ?? this.filters;
    // Data-only emits (e.g. a refreshed sales list over the same catalog)
    // leave the underlying products/filters untouched — share the
    // memoized views instead of paying O(n log n) recompute. The memos
    // stamp is the single adoption rule (P2-37): it matches only when
    // the resolved data pair is the pair the memos were derived from.
    final sharedMemos =
        _memos.matches(resolvedProducts, resolvedFilters) ? _memos : null;
    final next = CatalogState(
      status: status ?? this.status,
      allProducts: resolvedProducts,
      categories: categories ?? this.categories,
      filters: resolvedFilters,
      carouselIndex: carouselIndex ?? this.carouselIndex,
      recentQueries: recentQueries ?? this.recentQueries,
      flashSales: flashSales ?? this.flashSales,
      isOffline: isOffline ?? this.isOffline,
      isTruncated: isTruncated ?? this.isTruncated,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError: loadMoreError ?? this.loadMoreError,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      suggestions: suggestions ?? this.suggestions,
      flashProduct:
          clearFlashProduct ? null : (flashProduct ?? this.flashProduct),
      facets: clearFacets ? null : (facets ?? this.facets),
      pageIndex: pageIndex ?? this.pageIndex,
      totalPages: totalPages ?? this.totalPages,
      sharedMemos: sharedMemos,
    );
    return next;
  }

  @override
  List<Object?> get props => [
        status,
        allProducts,
        categories,
        filters,
        carouselIndex,
        recentQueries,
        flashSales,
        isOffline,
        isTruncated,
        hasMore,
        isLoadingMore,
        loadMoreError,
        nextCursor,
        suggestions,
        flashProduct,
        facets,
        pageIndex,
        totalPages,
      ];
}

/// Per-state lazy storage for [CatalogState]'s derived views. Mutable by
/// design but never compared in equality — see [CatalogState] docs.
/// Public only so the [CatalogState] constructor can accept a shared
/// instance from `copyWith`; not an app-facing API.
///
/// P2-37: instances are stamped with the exact (products, filters) pair
/// they were derived from and shared across [CatalogState.copyWith]
/// successors while the stamp matches. Adding a derived view needs no
/// adoption bookkeeping — the stamp is the only validity rule, and it
/// covers every entry because all views derive from that one pair
/// (server-facet fast paths in the getters bypass these fields entirely
/// whenever facets are present, exactly as before).
class CatalogMemos {
  CatalogMemos(this.sourceProducts, this.sourceFilters);

  /// The exact data pair every entry below was derived from.
  final List<Product> sourceProducts;
  final CatalogFilters sourceFilters;

  /// Whether memos derived from the stamped pair stay valid for
  /// ([products], [filters]): same list instance, equal filters.
  bool matches(List<Product> products, CatalogFilters filters) =>
      identical(sourceProducts, products) && sourceFilters == filters;

  List<String>? availableColors;
  Money? priceMin;
  Money? priceMax;
  Map<String, int>? categoryCount;
  List<Product>? visible;
  CatalogFilters? visibleKey;
  List<Product>? featured;
  Map<String, Product>? byId;
  final Map<String, List<Product>> byCategory = {};
}
