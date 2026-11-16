import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_state.dart';
import 'package:flutter_test/flutter_test.dart';

const _pageProduct = Product(
  id: 'p1',
  name: 'Page Silk',
  category: 'Silk',
  price: Money.egp(500),
  imageColor: 0xFF176B57,
  colors: ['Gold'],
);

void main() {
  test('server facets win over page-derived bounds, colors and counts', () {
    final state = CatalogState(
      status: CatalogStatus.ready,
      allProducts: const [_pageProduct],
      facets: const CatalogFacets(
        minPrice: Money.egp(100),
        maxPrice: Money.egp(900),
        colors: ['Emerald', 'Gold'],
        categoryCounts: {'Silk': 4, 'Cotton': 3},
        total: 7,
      ),
    );

    expect(state.catalogPriceMin, const Money.egp(100));
    expect(state.catalogPriceMax, const Money.egp(900));
    expect(state.availableColors, ['Emerald', 'Gold']);
    expect(state.categoryProductCount, {'Silk': 4, 'Cotton': 3});
  });

  test('without facets the loaded pages remain the fallback', () {
    final state = CatalogState(
      status: CatalogStatus.ready,
      allProducts: const [_pageProduct],
    );

    expect(state.catalogPriceMin, const Money.egp(500));
    expect(state.catalogPriceMax, const Money.egp(500));
    expect(state.availableColors, ['Gold']);
    expect(state.categoryProductCount, {'Silk': 1});
  });
}
