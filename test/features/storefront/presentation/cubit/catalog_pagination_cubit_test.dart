import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(String id) => Product(
      id: id,
      name: 'Product $id',
      category: 'Silk',
      price: const Money.egp(100),
      imageColor: 0xFF888888,
      sizes: const ['2m'],
      colors: const ['Emerald'],
      stock: const {'Emerald-2m': 3},
    );

CatalogPage _page(List<Product> products,
        {bool hasMore = false, CatalogCursor? cursor}) =>
    CatalogPage(products: products, hasMore: hasMore, nextCursor: cursor);

/// Facets whose total keeps `loadPage` unclamped (5 pages at size 24), so
/// page-jump tests exercise the walk instead of the totalPages clamp.
const _manyFacets = CatalogFacets(
  minPrice: Money.zero,
  maxPrice: Money.egp(1000),
  colors: ['Emerald'],
  categoryCounts: {'Silk': 100},
  total: 100,
);

class _PagedCatalog
    implements
        CatalogRepository,
        CatalogPagingRepository,
        CatalogFacetsRepository {
  _PagedCatalog(
    this.pages, {
    this.suggestions = const [],
    this.flashSales = const [],
    this.failProductById = false,
  });

  final List<Result<CatalogPage>> pages;
  final List<String> suggestions;
  final List<FlashSale> flashSales;
  final bool failProductById;

  /// Mutable so a test can succeed one query then fail the next.
  bool failSuggestions = false;

  CatalogFacets facets = const CatalogFacets(
    minPrice: Money.zero,
    maxPrice: Money.egp(1000),
    colors: ['Emerald'],
    categoryCounts: {'Silk': 1},
    total: 1,
  );
  Result<CatalogFacets>? facetsResult;
  int facetsCalls = 0;
  int categoryCalls = 0;

  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) async {
    facetsCalls++;
    return facetsResult ?? Success(facets);
  }

  final calls = <({CatalogFilters filters, CatalogCursor? cursor})>[];
  int _index = 0;

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async {
    calls.add((filters: filters, cursor: cursor));
    final index = _index < pages.length ? _index : pages.length - 1;
    _index++;
    return pages[index];
  }

  @override
  Future<Result<List<Product>>> fetchProducts() async {
    final all = <Product>[];
    for (final page in pages) {
      page.when(success: (p) => all.addAll(p.products), failure: (_) {});
    }
    return Success(all);
  }

  @override
  Future<Result<List<String>>> fetchCategories() async {
    categoryCalls++;
    return const Success(['All', 'Silk']);
  }

  @override
  Future<Result<Product>> fetchProductById(String id) async => failProductById
      ? const Failure(AppError('missing', code: 'not_found'))
      : Success(_product(id));

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async =>
      const Success([]);

  @override
  Product? findProductById(String id) {
    for (final page in pages) {
      var hit = page.when(
          success: (p) {
            for (final product in p.products) {
              if (product.id == id) return product;
            }
            return null;
          },
          failure: (_) => null);
      if (hit != null) return hit;
    }
    return null;
  }

  @override
  List<String> get defaultCategories => const ['Silk'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      Success(flashSales);

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) async =>
      failSuggestions
          ? const Failure(AppError('rpc missing', code: 'load_failed'))
          : Success(suggestions);

  @override
  Future<Result<List<Product>>> fetchProductsByIds(
          Iterable<String> ids) async =>
      Success(ids.map(findProductById).whereType<Product>().toList());
}

class _ControlledCatalog extends _PagedCatalog {
  _ControlledCatalog() : super(const []);

  final completers = <Completer<Result<CatalogPage>>>[];

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) {
    final completer = Completer<Result<CatalogPage>>();
    completers.add(completer);
    return completer.future;
  }
}

class _BareCatalog implements CatalogRepository {
  _BareCatalog(this.product);

  final Product product;

  @override
  Future<Result<List<Product>>> fetchProducts() async => Success([product]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All']);

  @override
  Future<Result<Product>> fetchProductById(String id) async => id == product.id
      ? Success(product)
      : const Failure(AppError('missing', code: 'not_found'));

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async =>
      const Success([]);

  @override
  Product? findProductById(String id) => id == product.id ? product : null;

  @override
  List<String> get defaultCategories => const ['All'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

class _ControlledFacetsCatalog extends _PagedCatalog {
  _ControlledFacetsCatalog()
      : super([
          Success(_page([_product('p1')])),
        ]);

  final facetsCompleters = <Completer<Result<CatalogFacets>>>[];

  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) {
    facetsCalls++;
    final completer = Completer<Result<CatalogFacets>>();
    facetsCompleters.add(completer);
    return completer.future;
  }
}

void main() {
  test('load keeps the first page and its cursor', () async {
    final p1 = _product('p1');
    final cubit = CatalogCubit(_PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
    ]));

    await cubit.load();

    expect(cubit.state.allProducts.map((p) => p.id), ['p1']);
    expect(cubit.state.hasMore, isTrue);
    expect(cubit.state.nextCursor?.id, 'p1');
    await cubit.close();
  });

  test('loadPage walks keyset pages, shows the target page and caches it',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    // Queue order follows the live walk: first load, then loadPage(1)
    // re-walks from page zero (cursor null, then the p1 cursor).
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ])
      ..facets = _manyFacets;
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.totalPages, 5);

    await cubit.loadPage(1);

    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);
    expect(cubit.state.pageIndex, 1);
    expect(repo.calls.map((c) => c.cursor?.id), [null, null, 'p1']);

    // Fetched pages are cached: jumping back and forth issues no fetch.
    final callsAfterWalk = repo.calls.length;
    await cubit.loadPage(0);
    expect(cubit.state.pageIndex, 0);
    expect(cubit.state.allProducts.map((p) => p.id), ['p1']);
    await cubit.loadPage(1);
    expect(repo.calls.length, callsAfterWalk);
    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);
    await cubit.close();
  });

  test('filter change resets the cursor and replaces the page', () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ]);
    final cubit = CatalogCubit(repo);
    await cubit.load();

    cubit.applyFilters(const CatalogFilters(category: 'Silk'));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(repo.calls.last.cursor, isNull);
    expect(repo.calls.last.filters.category, 'Silk');
    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);
    await cubit.close();
  });

  test('loadPage failure keeps the visible page and a repeat call retries',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    // load, then a loadPage(1) walk that fails on its second fetch, then
    // the retry walk (no partial cache survives the failed attempt).
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      const Failure(AppError('offline', code: 'load_failed')),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ])
      ..facets = _manyFacets;
    final cubit = CatalogCubit(repo);
    await cubit.load();
    await Future<void>.delayed(Duration.zero);

    await cubit.loadPage(1);
    expect(cubit.state.allProducts.map((p) => p.id), ['p1']);
    expect(cubit.state.pageIndex, 0);
    expect(cubit.state.loadMoreError, isTrue);

    // The user's page tap is the retry: loadPage has no error gate, so
    // the same call re-walks from page zero and lands on page two.
    await cubit.loadPage(1);
    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);
    expect(cubit.state.pageIndex, 1);
    expect(cubit.state.loadMoreError, isFalse);
    await cubit.close();
  });

  test('a stale first-page response cannot overwrite a newer one', () async {
    final repo = _ControlledCatalog();
    final cubit = CatalogCubit(repo);

    final first = cubit.loadFirstPage();
    final second = cubit.loadFirstPage();
    expect(repo.completers, hasLength(2));

    repo.completers[1].complete(Success(_page([_product('new')])));
    await second;
    repo.completers[0].complete(Success(_page([_product('old')])));
    await first;

    expect(cubit.state.allProducts.map((p) => p.id), ['new']);
    await cubit.close();
  });

  test('a flash product outside the loaded page is fetched by id', () async {
    final cubit = CatalogCubit(_PagedCatalog([
      Success(_page([_product('p1')])),
    ], flashSales: const [
      FlashSale(productId: 'p9', discountPct: 15)
    ]));

    await cubit.loadFlashSales();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.flashProduct?.id, 'p9');
    await cubit.close();
  });

  test('a failed flash product fetch degrades without throwing', () async {
    final cubit = CatalogCubit(_PagedCatalog([
      Success(_page([_product('p1')])),
    ], flashSales: const [
      FlashSale(productId: 'p9', discountPct: 15)
    ], failProductById: true));

    await cubit.loadFlashSales();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.flashProduct, isNull);
    await cubit.close();
  });

  test('query suggestions come from the server with stale-query protection',
      () async {
    final cubit = CatalogCubit(_PagedCatalog([
      Success(_page([_product('p1')])),
    ], suggestions: const [
      'Silk'
    ]));

    cubit.updateQuery('sil');
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(cubit.state.suggestions, const ['Silk']);

    cubit.updateQuery('');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(cubit.state.suggestions, isEmpty);
    await cubit.close();
  });

  test('a failed suggestion RPC clears stale suggestions without surfacing',
      () async {
    final repo = _PagedCatalog(
      [
        Success(_page([_product('p1')])),
      ],
      suggestions: const ['Silk'],
    );
    final cubit = CatalogCubit(repo);

    cubit.updateQuery('sil');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(cubit.state.suggestions, const ['Silk']);

    repo.failSuggestions = true;
    cubit.updateQuery('cot');
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(cubit.state.suggestions, isEmpty);
    expect(cubit.state.status, isNot(CatalogStatus.error));
    await cubit.close();
  });

  test('load emits the server facets for the current filters', () async {
    const facets = CatalogFacets(
      minPrice: Money.egp(100),
      maxPrice: Money.egp(900),
      colors: ['Emerald', 'Gold'],
      categoryCounts: {'Silk': 4, 'Cotton': 3},
      total: 7,
    );
    final repo = _PagedCatalog([
      Success(_page([_product('p1')])),
    ])
      ..facets = facets;
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.facets, facets);
    expect(repo.facetsCalls, 1);
    await cubit.close();
  });

  test('a stale facets response cannot overwrite a newer one', () async {
    final repo = _ControlledFacetsCatalog();
    final cubit = CatalogCubit(repo);

    await cubit.load();
    cubit.applyFilters(const CatalogFilters(category: 'Silk'));
    await Future<void>.delayed(Duration.zero);

    expect(repo.facetsCompleters, hasLength(2));

    const newer = CatalogFacets(
      minPrice: Money.egp(200),
      maxPrice: Money.egp(800),
      colors: ['Gold'],
      categoryCounts: {'Silk': 2},
      total: 2,
    );
    const older = CatalogFacets(
      minPrice: Money.egp(1),
      maxPrice: Money.egp(2),
      colors: ['Stale'],
      categoryCounts: {'Stale': 1},
      total: 1,
    );

    repo.facetsCompleters[1].complete(const Success(newer));
    await Future<void>.delayed(Duration.zero);
    repo.facetsCompleters[0].complete(const Success(older));
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.facets, newer);
    await cubit.close();
  });

  test('a failed facets call clears them without erroring the page', () async {
    final repo = _PagedCatalog([
      Success(_page([_product('p1')])),
    ])
      ..facetsResult =
          const Failure(AppError('rpc missing', code: 'load_failed'));
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.facets, isNull);
    expect(cubit.state.status, CatalogStatus.ready);
    await cubit.close();
  });

  test('the paging extension resolves ids through findProductById', () async {
    final repo = _BareCatalog(_product('p1'));

    final result = await repo.fetchProductsByIds(['p1', 'missing']);

    expect(
      (result as Success<List<Product>>).value.map((p) => p.id),
      ['p1'],
    );
  });

  test('repeated loadPage calls after a failure re-walk until one succeeds',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    // The queue interleaves walk successes with failures so each
    // loadPage(1) attempt costs two fetches (page 0, then page 1).
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      const Failure(AppError('offline', code: 'load_failed')),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      const Failure(AppError('offline', code: 'load_failed')),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ])
      ..facets = _manyFacets;
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await Future<void>.delayed(Duration.zero);
    expect(repo.calls.length, 1);

    // Live loadPage has no loadMoreError gate: every call reissues the
    // full walk, so repeated page taps keep retrying while offline.
    await cubit.loadPage(1);
    expect(cubit.state.loadMoreError, isTrue);
    expect(repo.calls.length, 3);
    expect(repo.calls.last.cursor?.id, 'p1');

    await cubit.loadPage(1);
    expect(cubit.state.loadMoreError, isTrue);
    expect(repo.calls.length, 5);
    // Each attempt restarts the walk at page zero.
    expect(repo.calls[3].cursor, isNull);

    await cubit.loadPage(1);
    expect(repo.calls.length, 7);
    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);
    expect(cubit.state.pageIndex, 1);
    expect(cubit.state.loadMoreError, isFalse);
    await cubit.close();
  });

  test('categories are fetched once; a failed read is not cached', () async {
    final repo = _PagedCatalog([
      Success(_page([_product('p1')])),
      Success(_page([_product('p2')])),
    ]);
    final cubit = CatalogCubit(repo);

    await cubit.load();
    expect(repo.categoryCalls, 1);

    cubit.applyFilters(const CatalogFilters(category: 'Silk'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(repo.categoryCalls, 1);
    expect(cubit.state.categories, const ['All', 'Silk']);

    await cubit.refreshCategories();
    expect(repo.categoryCalls, 2);
    await cubit.close();
  });

  test('switching pages keeps visible sorted and the id memo follows',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ])
      ..facets = _manyFacets;
    final cubit = CatalogCubit(repo);

    // Apply the sort first so the first page is still p1.
    cubit.applyFilters(const CatalogFilters(sort: CatalogSort.name));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cubit.state.visible.map((p) => p.id), ['p1']);
    // Prime the id memo on page zero.
    expect(cubit.state.findProductById('p1')?.id, 'p1');

    await cubit.loadPage(1);

    // The visible page is now page two only; a stale memo would still
    // resolve p1 (or miss p2) after the switch.
    expect(cubit.state.visible.map((p) => p.id), ['p2']);
    expect(cubit.state.findProductById('p2')?.id, 'p2');
    expect(cubit.state.findProductById('p1'), isNull);
    expect(cubit.state.allProducts.map((p) => p.id), ['p2']);

    // Jumping back serves the cached first page with its own memo.
    await cubit.loadPage(0);
    expect(cubit.state.visible.map((p) => p.id), ['p1']);
    expect(cubit.state.findProductById('p1')?.id, 'p1');
    await cubit.close();
  });
}
