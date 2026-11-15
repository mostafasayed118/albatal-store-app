import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/product_details_cubit.dart';
import 'package:al_batal_elite/shared/services/analytics_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingSink implements AnalyticsSink {
  final events = <({String name, Map<String, dynamic> props})>[];

  @override
  Future<void> send(String name, Map<String, dynamic> props) async {
    events.add((name: name, props: props));
  }

  @override
  Future<void> sendBatch(
      List<({String name, Map<String, dynamic> props})> batch) async {
    events.addAll(batch);
  }
}

class _CartRepo implements CartRepository {
  @override
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId) async =>
      const Success([]);

  @override
  Future<Result<void>> writeCart(List<CartItem> items) async =>
      const Success(null);
}

class _Catalog implements CatalogRepository {
  _Catalog(this.product);

  final Product product;

  @override
  Future<Result<List<Product>>> fetchProducts() async => Success([product]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['Silk']);

  @override
  Future<Result<Product>> fetchProductById(String id) async => Success(product);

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
  List<String> get defaultCategories => const ['Silk'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

Product _product() => const Product(
      id: 'p1',
      name: 'Royal Emerald Silk',
      category: 'Silk',
      price: Money.egp(1290),
      imageColor: 0xFF888888,
      sizes: ['2m'],
      colors: ['Emerald'],
      stock: {'Emerald-2m': 5},
    );

void main() {
  test('add_to_cart logs the product, quantity and minor-unit price', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final cubit = CartCubit(_CartRepo(), analytics: analytics);

    cubit.add(_product(), quantity: 2);
    await analytics.flush();

    expect(sink.events, hasLength(1));
    expect(sink.events.single.name, AnalyticsService.addToCart);
    expect(sink.events.single.props, {
      'product_id': 'p1',
      'quantity': 2,
      'price_cents': 129000,
    });
  });

  test('a sample add carries the sample flag', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final cubit = CartCubit(_CartRepo(), analytics: analytics);

    cubit.addSample(_product(), color: 'Emerald');
    await analytics.flush();

    expect(sink.events.single.name, AnalyticsService.addToCart);
    expect(sink.events.single.props['sample'], isTrue);
    expect(sink.events.single.props['quantity'], 1);
  });

  test('updating a cart line does not re-emit add_to_cart', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final cubit = CartCubit(_CartRepo(), analytics: analytics);

    cubit.add(_product(), quantity: 1);
    cubit.update('p1-Emerald-2m', 3);
    await analytics.flush();

    expect(sink.events, hasLength(1));
    expect(sink.events.single.name, AnalyticsService.addToCart);
  });

  test('product_view fires once per load, not on selection changes', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final cubit =
        ProductDetailsCubit(_Catalog(_product()), analytics: analytics);

    await cubit.loadProduct('p1');
    cubit.color('Emerald');
    cubit.length('2m');
    await analytics.flush();

    expect(sink.events, hasLength(1));
    expect(sink.events.single.name, AnalyticsService.productView);
    expect(sink.events.single.props, {
      'product_id': 'p1',
      'name': 'Royal Emerald Silk',
      'category': 'Silk',
      'price_cents': 129000,
    });
  });
}
