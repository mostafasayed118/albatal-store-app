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
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_search_suggestions_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/flash_sale_cubit.dart';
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

  test('loadMore appends the next page and clears the cursor at the end',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ]);
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await cubit.loadMore();

    expect(cubit.state.allProducts.map((p) => p.id), ['p1', 'p2']);
    expect(cubit.state.hasMore, isFalse);
    expect(cubit.state.nextCursor, isNull);
    expect(repo.calls.last.cursor?.id, 'p1');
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

  test('loadMore failure keeps loaded items and retry succeeds', () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      const Failure(AppError('offline', code: 'load_failed')),
      Success(_page([p2])),
    ]);
    final cubit = CatalogCubit(repo);
    await cubit.load();

    await cubit.loadMore();
    expect(cubit.state.allProducts.map((p) => p.id), ['p1']);
    expect(cubit.state.loadMoreError, isTrue);
    expect(cubit.state.hasMore, isTrue);

    // Old behaviour: a second loadMore() retried the failed page.
    // New behaviour: scroll-driven loadMore() is gated on loadMoreError;
    // the explicit footer retry is retryLoadMore().
    await cubit.retryLoadMore();
    expect(cubit.state.allProducts.map((p) => p.id), ['p1', 'p2']);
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
    final repo = _PagedCatalog([
      Success(_page([_product('p1')])),
    ], flashSales: const [
      FlashSale(productId: 'p9', discountPct: 15)
    ]);
    final cubit = FlashSaleCubit(
      repo,
      fetchProduct: (id) async => (await repo.fetchProductById(id))
          .when(success: (p) => p, failure: (_) => null),
    );

    await cubit.loadFlashSales();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.flashProduct?.id, 'p9');
    await cubit.close();
  });

  test('a failed flash product fetch degrades without throwing', () async {
    final repo = _PagedCatalog([
      Success(_page([_product('p1')])),
    ], flashSales: const [
      FlashSale(productId: 'p9', discountPct: 15)
    ], failProductById: true);
    final cubit = FlashSaleCubit(
      repo,
      fetchProduct: (id) async => (await repo.fetchProductById(id))
          .when(success: (p) => p, failure: (_) => null),
    );

    await cubit.loadFlashSales();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.flashProduct, isNull);
    await cubit.close();
  });

  test('query suggestions come from the server with stale-query protection',
      () async {
    final cubit = CatalogSearchSuggestionsCubit(_PagedCatalog([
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
    final cubit = CatalogSearchSuggestionsCubit(repo);

    cubit.updateQuery('sil');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(cubit.state.suggestions, const ['Silk']);

    repo.failSuggestions = true;
    cubit.updateQuery('cot');
    await Future<void>.delayed(const Duration(milliseconds: 400));

    // Suggestion failures never surface: the state just empties so the
    // page falls back to its local name matcher.
    expect(cubit.state.suggestions, isEmpty);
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

  test('repeated loadMore after a failure issues no further page requests',
      () async {
    final p1 = _product('p1');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      const Failure(AppError('offline', code: 'load_failed')),
      Success(_page([_product('p2')])),
    ]);
    final cubit = CatalogCubit(repo);

    await cubit.load();
    await cubit.loadMore();
    expect(cubit.state.loadMoreError, isTrue);
    final callsAfterFailure = repo.calls.length;

    // Simulates repeated scroll notifications in the prefetch zone.
    await cubit.loadMore();
    await cubit.loadMore();
    await cubit.loadMore();
    expect(repo.calls.length, callsAfterFailure);

    // The footer's explicit retry is the only path that reissues the fetch.
    await cubit.retryLoadMore();
    expect(repo.calls.length, callsAfterFailure + 1);
    expect(cubit.state.allProducts.map((p) => p.id), ['p1', 'p2']);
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

  test('appending a page keeps visible sorted and the id memo correct',
      () async {
    final p1 = _product('p1');
    final p2 = _product('p2');
    final repo = _PagedCatalog([
      Success(
          _page([p1], hasMore: true, cursor: const CatalogCursor(id: 'p1'))),
      Success(_page([p2])),
    ]);
    final cubit = CatalogCubit(repo);

    // Apply the sort first so the first page is still p1.
    cubit.applyFilters(const CatalogFilters(sort: CatalogSort.name));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cubit.state.visible.map((p) => p.id), ['p1']);
    // Prime the id memo on the pre-append state so the append path must
    // extend it rather than build it fresh.
    expect(cubit.state.findProductById('p1')?.id, 'p1');

    await cubit.loadMore();

    // A stale memo would still show only p1 after the append.
    expect(cubit.state.visible.map((p) => p.id), ['p1', 'p2']);
    expect(cubit.state.findProductById('p2')?.id, 'p2');
    expect(cubit.state.allProducts.map((p) => p.id), ['p1', 'p2']);
    await cubit.close();
  });
}
