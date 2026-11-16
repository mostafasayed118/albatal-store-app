import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('value equality covers the collections, not just identity', () {
    const a = CatalogFacets(
      minPrice: Money.egp(100),
      maxPrice: Money.egp(900),
      colors: ['Emerald', 'Gold'],
      categoryCounts: {'Silk': 4, 'Cotton': 3},
      total: 7,
    );
    const b = CatalogFacets(
      minPrice: Money.egp(100),
      maxPrice: Money.egp(900),
      colors: ['Emerald', 'Gold'],
      categoryCounts: {'Silk': 4, 'Cotton': 3},
      total: 7,
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.isEmpty, isFalse);
  });

  test('an empty facet result is distinguishable', () {
    const empty = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.zero,
      colors: [],
      categoryCounts: {},
      total: 0,
    );

    expect(empty.isEmpty, isTrue);
    expect(
      empty,
      const CatalogFacets(
        minPrice: Money.zero,
        maxPrice: Money.zero,
        colors: [],
        categoryCounts: {},
        total: 0,
      ),
    );
  });
}
