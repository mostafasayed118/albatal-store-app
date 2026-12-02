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

  test('equal maps with different insertion order stay equal and hash alike',
      () {
    const a = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.egp(1000),
      colors: ['Emerald'],
      categoryCounts: {'Silk': 4, 'Cotton': 3},
      total: 7,
    );
    const b = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.egp(1000),
      colors: ['Emerald'],
      categoryCounts: {'Cotton': 3, 'Silk': 4},
      total: 7,
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('different list lengths and values are not equal', () {
    const base = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.egp(1000),
      colors: ['Emerald'],
      categoryCounts: {'Silk': 1},
      total: 1,
    );
    const longer = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.egp(1000),
      colors: ['Emerald', 'Gold'],
      categoryCounts: {'Silk': 1},
      total: 1,
    );
    const different = CatalogFacets(
      minPrice: Money.zero,
      maxPrice: Money.egp(1000),
      colors: ['Gold'],
      categoryCounts: {'Silk': 1},
      total: 1,
    );

    expect(base, isNot(longer));
    expect(base, isNot(different));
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
