import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/product_details_cubit.dart';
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
  sizes: ['1m'],
  stock: {'Gold-1m': 10},
);

void main() {
  test('a metered cut keeps the details CTA available', () {
    const state = DetailsState(
      status: DetailsStatus.ready,
      product: _metered,
      color: 'Gold',
      length: '2.5',
    );

    expect(state.stock, 4);
    expect(state.inStock, isTrue);
  });

  test('a cut beyond the remaining meters disables the CTA', () {
    const state = DetailsState(
      status: DetailsStatus.ready,
      product: _metered,
      color: 'Gold',
      length: '11',
    );

    expect(state.stock, 0);
    expect(state.inStock, isFalse);
  });
}
