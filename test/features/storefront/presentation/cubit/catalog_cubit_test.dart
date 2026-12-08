import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_search_suggestions_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/flash_sale_cubit.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/fetch_related_stub.dart';

/// Stub repository that returns the fixed product list — no network, no I/O.
final class StubCatalogRepository
    with FetchRelatedFromProducts
    implements CatalogRepository {
  @override
  Future<Result<List<Product>>> fetchProducts() async =>
      Success(List.of(products));

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      Success(List.of(categories));

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    final product = products.where((p) => p.id == id).firstOrNull;
    if (product != null) return Success(product);
    return const Failure(AppError('Product not found'));
  }

  @override
  Product? findProductById(String id) =>
      products.where((p) => p.id == id).firstOrNull;

  @override
  List<String> get defaultCategories => categories;

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);
}

final class _CloseAwareCatalogRepository
    with FetchRelatedFromProducts
    implements CatalogRepository {
  _CloseAwareCatalogRepository({
    required this.products,
    required this.categories,
    required this.flashSales,
  });

  final Completer<Result<List<Product>>> products;
  final Completer<Result<List<String>>> categories;
  final Completer<Result<List<FlashSale>>> flashSales;

  @override
  Future<Result<List<Product>>> fetchProducts() => products.future;

  @override
  Future<Result<List<String>>> fetchCategories() => categories.future;

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('unused'));

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const [];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() => flashSales.future;
}

/// Repository whose product/category reads resolve on demand, one completer
/// per call, so overlapping loads can be completed out of order.
final class _OutOfOrderCatalogRepository
    with FetchRelatedFromProducts
    implements CatalogRepository {
  final productLoads = <Completer<Result<List<Product>>>>[];
  final categoryLoads = <Completer<Result<List<String>>>>[];

  @override
  Future<Result<List<Product>>> fetchProducts() {
    final completer = Completer<Result<List<Product>>>();
    productLoads.add(completer);
    return completer.future;
  }

  @override
  Future<Result<List<String>>> fetchCategories() {
    final completer = Completer<Result<List<String>>>();
    categoryLoads.add(completer);
    return completer.future;
  }

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('unused'));

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const [];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);
}

/// Stub repository that always fails.
final class FailingCatalogRepository
    with FetchRelatedFromProducts
    implements CatalogRepository {
  @override
  Future<Result<List<Product>>> fetchProducts() async =>
      const Failure(AppError('Catalog unavailable'));

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Failure(AppError('Catalog unavailable'));

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('Product not found'));

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const ['All'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);
}

/// Pre-seeded state with products loaded — avoids testing load() in every test.
CatalogState seededState([CatalogSort sort = CatalogSort.featured]) =>
    CatalogState(
      status: CatalogStatus.ready,
      allProducts: products,
      categories: categories,
      filters: CatalogFilters(sort: sort),
    );

void main() {
  group('CatalogCubit — load', () {
    blocTest<CatalogCubit, CatalogState>(
      'loads products via repository and transitions loading → ready',
      build: () => CatalogCubit(StubCatalogRepository()),
      act: (cubit) => cubit.load(),
      expect: () => [
        CatalogState(status: CatalogStatus.loading),
        isA<CatalogState>()
            .having((s) => s.status, 'status', CatalogStatus.ready)
            .having((s) => s.allProducts.length, 'products', 9)
            .having((s) => s.categories.length, 'categories', 6),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'transitions to error when the repository fails',
      build: () => CatalogCubit(FailingCatalogRepository()),
      act: (cubit) => cubit.load(),
      expect: () => [
        CatalogState(status: CatalogStatus.loading),
        CatalogState(status: CatalogStatus.error),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'can retry a failed load',
      build: () => CatalogCubit(FailingCatalogRepository()),
      act: (cubit) async {
        await cubit.load();
        await cubit.load();
      },
      expect: () => [
        CatalogState(status: CatalogStatus.loading),
        CatalogState(status: CatalogStatus.error),
        CatalogState(status: CatalogStatus.loading),
        CatalogState(status: CatalogStatus.error),
      ],
    );

    test('applies only the latest of two overlapping loads', () async {
      final repo = _OutOfOrderCatalogRepository();
      final cubit = CatalogCubit(repo);
      addTearDown(cubit.close);

      final first = cubit.load();
      final second = cubit.load();
      expect(repo.productLoads, hasLength(2));

      // The newer load resolves first.
      repo.categoryLoads[1].complete(const Success(['All']));
      repo.productLoads[1].complete(Success([products.first]));
      await second;

      expect(cubit.state.status, CatalogStatus.ready);
      expect(cubit.state.allProducts, [products.first]);
      expect(cubit.state.categories, const ['All']);

      // The stale first load resolves afterwards and must not clobber it.
      repo.categoryLoads[0].complete(const Success(['Stale']));
      repo.productLoads[0].complete(const Success(products));
      await first;

      expect(cubit.state.allProducts, [products.first]);
      expect(cubit.state.categories, const ['All']);
    });

    test('a product load that resolves after close does not emit', () async {
      final products = Completer<Result<List<Product>>>();
      final categories = Completer<Result<List<String>>>();
      final cubit = CatalogCubit(_CloseAwareCatalogRepository(
        products: products,
        categories: categories,
        flashSales: Completer<Result<List<FlashSale>>>(),
      ));
      final load = cubit.load();

      await cubit.close();
      products.complete(const Success([]));
      categories.complete(const Success([]));

      await expectLater(load, completes);
    });
  });

  group('FlashSaleCubit — flash sales', () {
    test('a flash response that resolves after close does not emit', () async {
      final flashSales = Completer<Result<List<FlashSale>>>();
      final cubit = FlashSaleCubit(_CloseAwareCatalogRepository(
        products: Completer<Result<List<Product>>>(),
        categories: Completer<Result<List<String>>>(),
        flashSales: flashSales,
      ));
      final load = cubit.loadFlashSales();

      await cubit.close();
      flashSales.complete(const Success([]));

      await expectLater(load, completes);
    });
  });

  group('CatalogSearchSuggestionsCubit — recent queries', () {
    blocTest<CatalogSearchSuggestionsCubit, CatalogSearchSuggestionsState>(
      'records recent queries after debounce settles',
      build: () => CatalogSearchSuggestionsCubit(StubCatalogRepository()),
      act: (cubit) {
        cubit.updateQuery('silk');
        cubit.updateQuery('velvet');
      },
      wait: const Duration(milliseconds: 500),
      verify: (cubit) {
        expect(cubit.state.recentQueries, ['velvet']);
      },
    );

    blocTest<CatalogSearchSuggestionsCubit, CatalogSearchSuggestionsState>(
      'debounces rapid queries — only the last triggers a recent record',
      build: () => CatalogSearchSuggestionsCubit(StubCatalogRepository()),
      act: (cubit) {
        cubit.updateQuery('s');
        cubit.updateQuery('si');
        cubit.updateQuery('silk');
      },
      wait: const Duration(milliseconds: 500),
      verify: (cubit) {
        expect(cubit.state.recentQueries, ['silk']);
      },
    );
  });

  group('CatalogCubit — filtering', () {
    blocTest<CatalogCubit, CatalogState>(
      'filters catalog results by a case-insensitive product query',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) => cubit.updateQuery('VELVET'),
      wait: const Duration(milliseconds: 400),
      verify: (cubit) {
        expect(cubit.state.filters.query, 'VELVET');
        expect(cubit.state.visible, hasLength(2));
        expect(cubit.state.visible.every((p) => p.name.contains('Velvet')),
            isTrue);
      },
    );

    blocTest<CatalogCubit, CatalogState>(
      'orders the full catalog by descending price',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) => cubit.filters.selectSort(CatalogSort.priceHighToLow),
      verify: (cubit) => expect(
        cubit.state.visible.map((product) => product.price.minorUnits),
        [
          const Money.egp(1340).minorUnits,
          const Money.egp(1290).minorUnits,
          const Money.egp(1050).minorUnits,
          const Money.egp(980).minorUnits,
          const Money.egp(820).minorUnits,
          const Money.egp(720).minorUnits,
          const Money.egp(690).minorUnits,
          const Money.egp(580).minorUnits,
          const Money.egp(540).minorUnits,
        ],
      ),
    );

    blocTest<CatalogCubit, CatalogState>(
      'clears query, category, and sorting together',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) {
        cubit.updateQuery('silk');
        cubit.filters.select('Silk');
        cubit.filters.selectSort(CatalogSort.name);
        cubit.filters.clearFilters();
      },
      wait: const Duration(milliseconds: 400),
      verify: (cubit) {
        expect(cubit.state.filters.category, 'All');
        expect(cubit.state.filters.query, '');
        expect(cubit.state.filters.sort, CatalogSort.featured);
      },
    );
  });

  group('CatalogCubit — color filter', () {
    blocTest<CatalogCubit, CatalogState>(
      'filters products by color',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) => cubit.filters.setColorFilter('Emerald'),
      verify: (cubit) {
        expect(cubit.state.filters.colorFilter, 'Emerald');
        expect(cubit.state.visible, hasLength(1));
        expect(cubit.state.visible.first.name, 'Royal Emerald Silk');
      },
    );

    blocTest<CatalogCubit, CatalogState>(
      'toggles color filter off when same color selected again',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) {
        cubit.filters.setColorFilter('Emerald');
        cubit.filters.setColorFilter('Emerald');
      },
      verify: (cubit) {
        expect(cubit.state.filters.colorFilter, isEmpty);
        expect(cubit.state.visible.length, 9);
      },
    );
  });

  group('CatalogCubit — price range filter', () {
    blocTest<CatalogCubit, CatalogState>(
      'filters products by price range',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) => cubit.filters
          .setPriceRange(const Money.egp(500), const Money.egp(800)),
      verify: (cubit) {
        expect(cubit.state.filters.priceMin, const Money.egp(500));
        expect(cubit.state.filters.priceMax, const Money.egp(800));
        for (final p in cubit.state.visible) {
          expect(
              p.price.minorUnits,
              inInclusiveRange(const Money.egp(500).minorUnits,
                  const Money.egp(800).minorUnits));
        }
      },
    );
  });

  group('CatalogCubit — newest sort', () {
    blocTest<CatalogCubit, CatalogState>(
      'sorts products by newest (id descending)',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) => cubit.filters.selectSort(CatalogSort.newest),
      verify: (cubit) {
        expect(cubit.state.filters.sort, CatalogSort.newest);
        final ids = cubit.state.visible.map((p) => p.id).toList();
        for (var i = 0; i < ids.length - 1; i++) {
          expect(ids[i].compareTo(ids[i + 1]), greaterThanOrEqualTo(0));
        }
      },
    );
  });

  group('CatalogCubit — combined filters', () {
    blocTest<CatalogCubit, CatalogState>(
      'clears query, category, and sorting together',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) {
        cubit.filters.select('Silk');
        cubit.filters
            .setPriceRange(const Money.egp(1200), const Money.egp(1400));
      },
      verify: (cubit) {
        // Both silk products are in this price range
        expect(cubit.state.visible.length, 2);
        expect(cubit.state.visible.every((p) => p.category == 'Silk'), isTrue);
      },
    );

    blocTest<CatalogCubit, CatalogState>(
      'clearFilters resets all filters',
      build: () => CatalogCubit(StubCatalogRepository()),
      seed: seededState,
      act: (cubit) {
        cubit.filters.select('Silk');
        cubit.filters.setColorFilter('Emerald');
        cubit.filters
            .setPriceRange(const Money.egp(500), const Money.egp(1000));
        cubit.updateQuery('silk');
        cubit.filters.clearFilters();
      },
      wait: const Duration(milliseconds: 100),
      verify: (cubit) {
        expect(cubit.state.filters.category, 'All');
        expect(cubit.state.filters.colorFilter, isEmpty);
        expect(cubit.state.filters.priceMin, Money.zero);
        expect(cubit.state.filters.priceMax, const Money.egp(999999));
        expect(cubit.state.filters.query, isEmpty);
        expect(cubit.state.filters.sort, CatalogSort.featured);
        expect(cubit.state.visible.length, 9);
      },
    );
  });

  group('CatalogCubit — availableColors', () {
    test('returns unique variant color names from products', () async {
      final cubit = CatalogCubit(StubCatalogRepository());
      expect(cubit.state.availableColors, isEmpty);
      await cubit.load();
      // Variant-derived (p.colors), not the imageColor placeholder bucket:
      // 'Pearl' exists only as a variant color, never as an imageColor.
      expect(cubit.state.availableColors, contains('Emerald'));
      expect(cubit.state.availableColors, contains('Gold'));
      expect(cubit.state.availableColors, contains('Pearl'));
      expect(cubit.state.availableColors.length, 23);
      unawaited(cubit.close());
    });
  });

  group('FlashSaleState — discountLabel', () {
    test('derives from the first flash sale', () {
      const s = FlashSaleState(
        flashSales: [
          FlashSale(productId: 'p1', discountPct: 20),
          FlashSale(productId: 'p2', discountPct: 30),
        ],
      );
      expect(s.discountLabel, '-20%');
    });

    test('falls back to the legacy placeholder when no sale is active', () {
      expect(const FlashSaleState().discountLabel, '-15%');
    });
  });
}
