import '../../../core/entities/product.dart';

/// Default page size for the bounded full-catalog fetch.
///
/// KNOWN CEILING: search, category/color/price filtering and sorting all
/// run client-side over the fetched page (`CatalogState.visible`), so any
/// product beyond this bound is invisible to the storefront UI — an
/// unbounded catalog is silently truncated. The value is large enough for
/// the seeded catalog and the full-page case is logged as a truncation
/// signal; raising it or moving search server-side is the owner's call
/// (see `docs/perf-budget.md`).
const kCatalogFetchPageSize = 100;

/// Shared in-memory catalog state for the split Supabase repositories
/// (P1-06): the base, paging, and facets repositories all read and write
/// through one instance so the synchronous id index stays the single
/// source of truth for cart/wishlist hydration.
///
/// Carries the in-memory half of the old `SupabaseCatalogRepository`
/// state: the full product list behind `findProductById`, the id index
/// over it, its freshness stamp, and the truncation flag. Persistence to
/// SharedPreferences stays with the repositories
/// (`catalog_persistent_cache.dart`).
///
/// Cache invalidation contract: [setCache] is the single choke point for
/// wholesale replacement (network fetch, offline restore, test helper).
/// It bumps [generation]; the paging and facets repositories stamp their
/// per-query caches with the generation they were filled under and treat
/// entries from older generations as misses — preserving the old
/// behavior where replacing the snapshot cleared both query caches.
/// [rememberProducts] only appends newly seen products and never bumps
/// the generation, so learned pages/ids do not invalidate query caches.
final class CatalogMemoryCache {
  /// How long the in-memory catalog snapshot is considered fresh.
  static const ttl = Duration(minutes: 5);

  List<Product>? _products;
  final Map<String, Product> _byId = {};
  DateTime? _stampedAt;
  int _generation = 0;

  /// Whether the last bounded fetch hit the page bound. Set by the base
  /// repository's fetch and by the paging repository's unfiltered first
  /// page; preserved across freshness hits so the UI banner survives TTL
  /// reads. Surfaced to `CatalogState.isTruncated` by the cubit.
  bool lastPageTruncated = false;

  /// The current snapshot, or null before the first successful load.
  List<Product>? get products => _products;

  /// Monotonic snapshot version; incremented by every [setCache].
  int get generation => _generation;

  /// Whether the snapshot is still inside its freshness window.
  bool get isFresh =>
      _products != null &&
      _stampedAt != null &&
      DateTime.now().difference(_stampedAt!) < ttl;

  /// O(1) id lookup over the snapshot index.
  Product? findById(String id) => _byId[id];

  /// Atomically replaces the snapshot and rebuilds the id index. If
  /// [products] contains duplicate ids the last entry wins.
  void setCache(List<Product> products) {
    _products = products;
    _stampedAt = DateTime.now();
    _byId
      ..clear()
      ..addEntries(products.map((p) => MapEntry(p.id, p)));
    _generation++;
  }

  /// Adds products learned from a later page or an id lookup to the
  /// snapshot without replacing it or invalidating query caches.
  ///
  /// The id index is the synchronous hydration path, so it must know
  /// every product the app has seen, not just the first keyset page.
  /// Returns the products that were actually new (already-known ids are
  /// skipped and never overwrite the indexed entry).
  List<Product> rememberProducts(List<Product> incoming) {
    final additions = <Product>[];
    for (final product in incoming) {
      if (_byId.containsKey(product.id)) continue;
      _byId[product.id] = product;
      additions.add(product);
    }
    if (additions.isEmpty) return additions;
    final base = _products;
    if (base != null) {
      _products = [...base, ...additions];
    }
    return additions;
  }
}
