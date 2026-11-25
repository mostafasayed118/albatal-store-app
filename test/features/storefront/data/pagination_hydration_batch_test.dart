import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/storefront_persistence.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/product_details_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

CartItem _line(Product product) => CartItem(
      product: product,
      color: 'Emerald',
      length: '2m',
      quantity: 1,
    );

/// Models a paginated catalog: the legacy snapshot holds only page one,
/// while an id lookup can still resolve a product from a later page.
final class _FirstPageOnlyCatalog
    implements CatalogRepository, CatalogPagingRepository {
  _FirstPageOnlyCatalog(
    this.firstPage,
    this.deepLinked, {
    this.byIdsFails = false,
    this.relatedFails = false,
    this.relatedThrows = false,
  });

  final Product firstPage;
  final Product deepLinked;
  final bool byIdsFails;
  final bool relatedFails;
  final bool relatedThrows;
  final batchIds = <String>[];
  final calls = <String>[];

  @override
  Future<Result<List<Product>>> fetchProducts() async {
    calls.add('fetchProducts');
    return Success([firstPage]);
  }

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['Silk']);

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    calls.add('fetchProductById:$id');
    return const Failure(AppError('Product not found'));
  }

  @override
  Future<Result<List<Product>>> fetchProductsByIds(Iterable<String> ids) async {
    batchIds.addAll(ids);
    if (byIdsFails) return const Failure(AppError('batch failed'));
    final wanted = ids.toSet();
    return Success([firstPage, deepLinked]
        .where((product) => wanted.contains(product.id))
        .toList());
  }

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async {
    if (relatedThrows) throw Exception('related unavailable');
    if (relatedFails) return const Failure(AppError('related failed'));
    return const Success([]);
  }

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async =>
      Success(CatalogPage(products: [firstPage], hasMore: false));

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) async =>
      const Success([]);

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const ['Silk'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

void main() {
  test('cart hydration resolves all persisted ids in one batch call', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final persistence = LocalStorefrontPersistence(prefs);
    final first = _product('p1');
    final outsidePageOne = _product('p2');
    await persistence.writeCart([_line(first), _line(outsidePageOne)]);

    var calls = 0;
    List<String>? requested;
    final items = await persistence.readCart(
      (_) => null,
      productsForIds: (ids) {
        calls++;
        requested = ids.toList();
        return [first, outsidePageOne];
      },
    );

    expect(calls, 1);
    expect(requested, ['p1', 'p2']);
    expect(items.map((item) => item.product.id), ['p1', 'p2']);
  });

  test('a failed batch degrades to the per-id resolver', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final persistence = LocalStorefrontPersistence(prefs);
    final product = _product('p9');
    await persistence.writeCart([_line(product)]);

    var lookups = 0;
    final items = await persistence.readCart(
      (id) async {
        lookups++;
        return id == 'p9' ? product : null;
      },
      productsForIds: (_) async => throw Exception('batch unavailable'),
    );

    expect(lookups, 1);
    expect(items.single.product.id, 'p9');
  });

  test('a deep link outside the cached first page resolves by id batch',
      () async {
    final catalog = _FirstPageOnlyCatalog(_product('p1'), _product('p2'));
    final cubit = ProductDetailsCubit(catalog);
    addTearDown(cubit.close);

    await cubit.loadProduct('p2');

    expect(catalog.batchIds, ['p2']);
    expect(cubit.state.status, DetailsStatus.ready);
    expect(cubit.state.product?.id, 'p2');
  });

  test('a failed deep-link id batch degrades to notFound', () async {
    final catalog = _FirstPageOnlyCatalog(
      _product('p1'),
      _product('p2'),
      byIdsFails: true,
    );
    final cubit = ProductDetailsCubit(catalog);
    addTearDown(cubit.close);

    await cubit.loadProduct('p2');

    expect(catalog.batchIds, ['p2']);
    expect(cubit.state.status, DetailsStatus.notFound);
  });

  test('a failed related fetch after the id retry still emits ready', () async {
    final catalog = _FirstPageOnlyCatalog(
      _product('p1'),
      _product('p2'),
      relatedFails: true,
    );
    final cubit = ProductDetailsCubit(catalog);
    addTearDown(cubit.close);

    await cubit.loadProduct('p2');

    expect(cubit.state.status, DetailsStatus.ready);
    expect(cubit.state.product?.id, 'p2');
    expect(cubit.state.relatedProducts, isEmpty);
  });

  test('a throwing related fetch after the id retry still emits ready',
      () async {
    final catalog = _FirstPageOnlyCatalog(
      _product('p1'),
      _product('p2'),
      relatedThrows: true,
    );
    final cubit = ProductDetailsCubit(catalog);
    addTearDown(cubit.close);

    await cubit.loadProduct('p2');

    expect(cubit.state.status, DetailsStatus.ready);
    expect(cubit.state.product?.id, 'p2');
    expect(cubit.state.relatedProducts, isEmpty);
  });
}
