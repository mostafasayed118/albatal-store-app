import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/storefront_persistence.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/reorder_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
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

class _WishlistRepo implements WishlistRepository {
  @override
  Future<Result<Set<String>>> readWishlist() async => const Success({});

  @override
  Future<Result<void>> writeWishlist(Set<String> ids) async =>
      const Success(null);
}

class _CatalogPageMiss implements CatalogRepository {
  _CatalogPageMiss(this.product);

  final Product product;
  final fetched = <String>[];

  @override
  Future<Result<List<Product>>> fetchProducts() async => Success([product]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['Silk']);

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    fetched.add(id);
    return Success(product);
  }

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
  List<String> get defaultCategories => const ['Silk'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

void main() {
  test('cart restore fetches a line by id when it is outside the loaded page',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final persistence = LocalStorefrontPersistence(prefs);
    final product = _product('p1');
    await persistence.writeCart([
      CartItem(
        product: product,
        color: 'Emerald',
        length: '2m',
        quantity: 1,
      )
    ]);

    var lookups = 0;
    final items = await persistence.readCart((id) async {
      lookups++;
      return id == 'p1' ? product : null;
    });

    expect(lookups, 1);
    expect(items.single.product.id, 'p1');
  });

  test('wishlist resolves an id outside the loaded page by id fetch', () async {
    final cubit = WishlistCubit(_WishlistRepo());
    cubit.toggle('p9');

    await cubit.resolveProducts(
      const [],
      fetchByIds: (ids) async => [if (ids.contains('p9')) _product('p9')],
    );

    expect(cubit.state.products.single.id, 'p9');
    await cubit.close();
  });

  test('reorder fetches a missing product by id before adding it', () async {
    final product = _product('p1');
    final catalog = _CatalogPageMiss(product);
    Product? added;
    final cubit = ReorderCubit(
      catalog: catalog,
      addToCart: (p, {color = '', length = '', quantity = 1}) => added = p,
    );

    await cubit.reorder(Order(
      id: 'o1',
      items: [
        CartItem(
          product: product,
          color: 'Emerald',
          length: '2m',
          quantity: 1,
        )
      ],
      subtotal: const Money.egp(100),
      shipping: Money.zero,
      total: const Money.egp(100),
      status: OrderStatus.delivered,
      placedAt: DateTime.utc(2026, 1, 1),
      paymentMethod: 'cod',
    ));

    expect(catalog.fetched, ['p1']);
    expect(added?.id, 'p1');
    expect(cubit.state.addedCount, 1);
    await cubit.close();
  });
}
