import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/local_cart_repository.dart';
import 'package:al_batal_elite/features/storefront/data/storefront_persistence.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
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

void main() {
  test('readCartBatched uses the persistence batch path', () async {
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
      ),
    ]);
    final repository = LocalCartRepository(persistence);

    var batchCalls = 0;
    final result = await repository.readCartBatched(
      (_) => null,
      productsForIds: (ids) {
        batchCalls++;
        return [product];
      },
    );

    expect(batchCalls, 1);
    final items = (result as Success<List<CartItem>>).value;
    expect(items.single.product.id, 'p1');
  });

  test('CartCubit restore reaches the batch capability', () async {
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
      ),
    ]);
    final cubit = CartCubit(
      LocalCartRepository(persistence),
      productBatchLookup: (ids) => [product],
    );
    addTearDown(cubit.close);

    await cubit.restore();

    expect(cubit.state.items.single.product.id, 'p1');
  });
}
