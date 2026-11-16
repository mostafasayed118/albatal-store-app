import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:flutter_test/flutter_test.dart';

const _metered = Product(
  id: 'silk',
  name: 'Metered Silk',
  category: 'Silk',
  price: Money.egp(400),
  imageColor: 0xFF176B57,
  sellByLength: true,
  minCutMeters: 0.5,
  colors: ['Gold'],
  sizes: ['1m', '2m', '5m'],
  stock: {'Gold-1m': 10},
);

void main() {
  test('resolves metered stock from the 1m baseline', () {
    expect(_metered.meteredBaselineSize, '1m');
    expect(_metered.availableCuts('Gold', '1m'), 10);
    expect(_metered.availableCuts('Gold', '2m'), 5);
    expect(_metered.availableCuts('Gold', '2.5'), 4);
    expect(_metered.availableCuts('Gold', '11'), 0);
  });

  test('falls back to the first meter size for legacy products', () {
    const legacy = Product(
      id: 'legacy',
      name: 'Legacy',
      category: 'Silk',
      price: Money.egp(400),
      imageColor: 0,
      sellByLength: true,
      colors: ['Gold'],
      sizes: ['3m', '6m'],
      stock: {'Gold-3m': 9},
    );

    expect(legacy.meteredBaselineSize, '3m');
    expect(legacy.availableCuts('Gold', '3'), 3);
  });

  test('fixed-size products keep the direct variant lookup', () {
    const fixed = Product(
      id: 'fixed',
      name: 'Fixed',
      category: 'Cotton',
      price: Money.egp(100),
      imageColor: 0,
      colors: ['Ivory'],
      sizes: ['2m'],
      stock: {'Ivory-2m': 3},
    );
    expect(fixed.availableCuts('Ivory', '2m'), 3);
    expect(fixed.availableCuts('Ivory', '3m'), 0);
  });
}
