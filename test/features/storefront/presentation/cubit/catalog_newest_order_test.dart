import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(String id) => Product(
      id: id,
      name: 'Fabric $id',
      category: 'Silk',
      price: const Money(1000),
      imageColor: 0xFF176B57,
    );

void main() {
  test('newest sort preserves server order instead of sorting by id', () {
    // Server returns created_at DESC for sort=newest (migration 083).
    // Ids are deliberately not monotonic with the server order.
    final state = CatalogState(
      allProducts: [_product('b-id'), _product('a-id'), _product('c-id')],
      filters: const CatalogFilters(sort: CatalogSort.newest),
    );

    expect(
      state.visible.map((p) => p.id),
      ['b-id', 'a-id', 'c-id'],
      reason: 'client must not re-sort newest by id string',
    );
  });
}
