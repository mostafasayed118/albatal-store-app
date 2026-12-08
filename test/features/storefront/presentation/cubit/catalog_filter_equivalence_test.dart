import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_search_suggestions_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(
  String id, {
  String name = 'Silk',
  String category = 'Silk',
  int price = 100,
  int gsm = 200,
  int widthCm = 150,
  String composition = 'silk',
  bool sellByLength = false,
  bool inStock = true,
  double rating = 4,
  bool remnant = false,
}) =>
    Product(
      id: id,
      name: name,
      category: category,
      price: Money.egp(price),
      imageColor: 0xFF888888,
      sizes: const ['2m'],
      colors: const ['Emerald'],
      stock: {if (inStock) 'Emerald-2m': 2},
      remnants: {if (remnant) 'Emerald-2m'},
      composition: composition,
      gsm: gsm,
      widthCm: widthCm,
      sellByLength: sellByLength,
      rating: rating,
    );

CatalogPage _page(List<Product> products,
        {bool hasMore = false, CatalogCursor? cursor}) =>
    CatalogPage(products: products, hasMore: hasMore, nextCursor: cursor);

final class _RecordingCatalog
    implements CatalogRepository, CatalogPagingRepository {
  _RecordingCatalog(this.pageAt);

  final CatalogPage Function(CatalogCursor? cursor) pageAt;
  final calls = <({CatalogFilters filters, CatalogCursor? cursor})>[];

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async {
    calls.add((filters: filters, cursor: cursor));
    return Success(pageAt(cursor));
  }

  @override
  Future<Result<List<Product>>> fetchProducts() async => const Success([]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All', 'Silk', 'Cotton']);

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('unused'));

  @override
  Future<Result<List<Product>>> fetchProductsByIds(
          Iterable<String> ids) async =>
      const Success([]);

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) async =>
      Success(query.isEmpty ? const <String>[] : ['$query suggestion']);

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async =>
      const Success([]);

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const ['All'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

Future<List<CatalogState>> _record(
  CatalogCubit cubit,
  void Function() act,
) async {
  final states = <CatalogState>[];
  final subscription = cubit.stream.listen(states.add);
  act();
  await Future<void>.delayed(Duration.zero);
  await subscription.cancel();
  return states;
}

void main() {
  test('select emits one draft state and preserves every other facet',
      () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);
    cubit
      ..filters.setFabricWeight(FabricWeight.heavy)
      ..filters.setFabricWidth(FabricWidth.wide)
      ..filters.setColorFilter('Gold')
      ..filters.setPriceRange(const Money.egp(100), const Money.egp(900));

    final before = cubit.state.filters;
    final states = await _record(cubit, () => cubit.filters.select('Cotton'));

    expect(states, hasLength(1));
    final next = states.single;
    expect(next.filters.category, 'Cotton');
    expect(next.filters.weight, before.weight);
    expect(next.filters.width, before.width);
    expect(next.filters.colorFilter, before.colorFilter);
    expect(next.filters.priceMin, before.priceMin);
    expect(next.filters.priceMax, before.priceMax);
    expect(next.filters.sort, before.sort);
    expect(next.status, CatalogStatus.initial);
    expect(next.allProducts, isEmpty);
  });

  test('selectSort emits one draft state and preserves every other facet',
      () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);
    cubit
      ..filters.select('Cotton')
      ..filters.setColorFilter('Gold');

    final before = cubit.state.filters;
    final states = await _record(
        cubit, () => cubit.filters.selectSort(CatalogSort.priceLowToHigh));

    expect(states, hasLength(1));
    expect(states.single.filters.sort, CatalogSort.priceLowToHigh);
    expect(states.single.filters.category, before.category);
    expect(states.single.filters.colorFilter, before.colorFilter);
  });

  test('setColorFilter toggles on then off and preserves other facets',
      () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);
    cubit.filters.select('Cotton');

    final states = await _record(cubit, () {
      cubit.filters.setColorFilter('Emerald');
      cubit.filters.setColorFilter('Emerald');
    });

    expect(states, hasLength(2));
    expect(states[0].filters.colorFilter, 'Emerald');
    expect(states[0].filters.category, 'Cotton');
    expect(states[1].filters.colorFilter, isEmpty);
    expect(states[1].filters.category, 'Cotton');
  });

  test('setPriceRange emits one state with both bounds', () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);

    final states = await _record(
      cubit,
      () => cubit.filters
          .setPriceRange(const Money.egp(500), const Money.egp(800)),
    );

    expect(states, hasLength(1));
    expect(states.single.filters.priceMin, const Money.egp(500));
    expect(states.single.filters.priceMax, const Money.egp(800));
  });

  test('draft facet setters emit one state each and preserve prior facets',
      () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);
    cubit.filters.select('Cotton');

    final states = await _record(cubit, () {
      cubit.filters.setFabricWeight(FabricWeight.heavy);
      cubit.filters.setFabricWidth(FabricWidth.wide);
      cubit.filters.setFabricKeyword('silk');
      cubit.filters.setInStockOnly(true);
      cubit.filters.setSellByLengthOnly(true);
      cubit.filters.setMinRating(4);
      cubit.filters.setRemnantsOnly(true);
    });

    expect(states, hasLength(7));
    expect(states[0].filters.weight, FabricWeight.heavy);
    expect(states[1].filters.width, FabricWidth.wide);
    expect(states[2].filters.fabricKeyword, 'silk');
    expect(states[3].filters.inStockOnly, isTrue);
    expect(states[4].filters.sellByLengthOnly, isTrue);
    expect(states[5].filters.minRating, 4);
    expect(states[6].filters.remnantsOnly, isTrue);
    for (final state in states) {
      expect(state.filters.category, 'Cotton');
    }
  });

  test('clearFabricFilters clears only the fabric facets', () async {
    final cubit = CatalogCubit(_RecordingCatalog((_) => _page(const [])));
    addTearDown(cubit.close);
    cubit
      ..filters.select('Cotton')
      ..filters.selectSort(CatalogSort.name)
      ..filters.setColorFilter('Gold')
      ..filters.setPriceRange(const Money.egp(100), const Money.egp(900))
      ..filters.setFabricWeight(FabricWeight.heavy)
      ..filters.setFabricWidth(FabricWidth.wide)
      ..filters.setFabricKeyword('silk')
      ..filters.setInStockOnly(true)
      ..filters.setSellByLengthOnly(true)
      ..filters.setMinRating(4)
      ..filters.setRemnantsOnly(true);

    final states = await _record(cubit, cubit.filters.clearFabricFilters);

    expect(states, hasLength(1));
    final filters = states.single.filters;
    expect(filters.weight, FabricWeight.any);
    expect(filters.width, FabricWidth.any);
    expect(filters.fabricKeyword, isEmpty);
    expect(filters.inStockOnly, isFalse);
    expect(filters.sellByLengthOnly, isFalse);
    expect(filters.minRating, 0);
    expect(filters.category, 'Cotton');
    expect(filters.sort, CatalogSort.name);
    expect(filters.colorFilter, 'Gold');
    expect(filters.priceMin, const Money.egp(100));
    expect(filters.priceMax, const Money.egp(900));
    expect(filters.remnantsOnly, isTrue);
  });

  test('clearFilters emits const CatalogFilters and does not load', () async {
    final repository = _RecordingCatalog((_) => _page(const []));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);
    cubit.filters.select('Cotton');

    final states = await _record(cubit, cubit.filters.clearFilters);
    await Future<void>.delayed(Duration.zero);

    expect(states, hasLength(1));
    expect(states.single.filters, const CatalogFilters());
    expect(repository.calls, isEmpty);
  });

  test('applyFilters emits the committed filters then loads with a null cursor',
      () async {
    final repository = _RecordingCatalog((_) => _page([_product('p1')]));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);
    const committed =
        CatalogFilters(category: 'Cotton', sort: CatalogSort.name);

    final states = await _record(cubit, () => cubit.applyFilters(committed));
    await Future<void>.delayed(Duration.zero);

    expect(states.first.filters, committed);
    expect(states[1].status, CatalogStatus.loading);
    expect(states.last.status, CatalogStatus.ready);
    expect(repository.calls, hasLength(1));
    expect(repository.calls.single.filters, committed);
    expect(repository.calls.single.cursor, isNull);
  });

  test('applyFilters with identical filters is a no-op', () async {
    final repository = _RecordingCatalog((_) => _page([_product('p1')]));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);
    const committed = CatalogFilters(category: 'Cotton');
    cubit.applyFilters(committed);
    await Future<void>.delayed(Duration.zero);
    repository.calls.clear();

    final states = await _record(cubit, () => cubit.applyFilters(committed));
    await Future<void>.delayed(Duration.zero);

    expect(states, isEmpty);
    expect(repository.calls, isEmpty);
  });

  test('applyFilters resets pagination after loadMore', () async {
    final repository = _RecordingCatalog((cursor) => cursor == null
        ? _page([_product('p1')],
            hasMore: true, cursor: const CatalogCursor(id: 'p1'))
        : _page([_product('p2')]));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);

    await cubit.load();
    await cubit.loadMore();
    expect(cubit.state.allProducts.map((p) => p.id), ['p1', 'p2']);
    repository.calls.clear();

    const committed = CatalogFilters(category: 'Cotton');
    cubit.applyFilters(committed);
    await Future<void>.delayed(Duration.zero);

    expect(repository.calls, hasLength(1));
    expect(repository.calls.single.cursor, isNull);
    expect(repository.calls.single.filters, committed);
    expect(cubit.state.allProducts.map((p) => p.id), ['p1']);
  });

  test('updateQuery keeps the debounce and emits the controller-computed query',
      () async {
    final repository = _RecordingCatalog((_) => _page([_product('p1')]));
    final cubit = CatalogCubit(repository);
    final suggestions = CatalogSearchSuggestionsCubit(repository);
    addTearDown(cubit.close);
    addTearDown(suggestions.close);

    final states = <CatalogState>[];
    final subscription = cubit.stream.listen(states.add);
    cubit.updateQuery(' velvet ');
    suggestions.updateQuery(' velvet ');
    expect(states, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 350));
    await subscription.cancel();

    expect(states, isNotEmpty);
    expect(states.first.filters.query, ' velvet ');
    expect(suggestions.state.recentQueries, ['velvet']);
    expect(repository.calls, isNotEmpty);
  });

  test('combined filter, sort and pagination keep the visible ordering',
      () async {
    final repository = _RecordingCatalog((_) => _page([
          _product('p1', name: 'Zebra', category: 'Cotton', price: 300),
          _product('p2', name: 'Alpha', category: 'Cotton', price: 100),
          _product('p3', name: 'Silk', category: 'Silk', price: 200),
        ]));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);

    await cubit.load();
    cubit.applyFilters(
      const CatalogFilters(category: 'Cotton', sort: CatalogSort.name),
    );
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.filters.category, 'Cotton');
    expect(cubit.state.filters.sort, CatalogSort.name);
    expect(cubit.state.visible.map((p) => p.name), ['Alpha', 'Zebra']);
  });

  test('a draft filter change preserves non-filter state', () async {
    final repository = _RecordingCatalog((_) => _page([_product('p1')]));
    final cubit = CatalogCubit(repository);
    addTearDown(cubit.close);
    await cubit.load();

    final before = cubit.state;
    final states =
        await _record(cubit, () => cubit.filters.setInStockOnly(true));

    expect(states, hasLength(1));
    final next = states.single;
    expect(next.filters.inStockOnly, isTrue);
    expect(next.allProducts, same(before.allProducts));
    expect(next.categories, same(before.categories));
    expect(next.status, before.status);
    expect(next.hasMore, before.hasMore);
    expect(next.nextCursor, before.nextCursor);
    expect(next.carouselIndex, before.carouselIndex);
  });
}
