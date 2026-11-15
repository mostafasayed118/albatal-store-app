import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product() => const Product(
      id: 'p1',
      name: 'Silk',
      category: 'Silk',
      price: Money.egp(100),
      imageColor: 0xFF888888,
      sizes: ['2m'],
      colors: ['Emerald'],
      stock: {'Emerald-2m': 2},
    );

void main() {
  test('cursor equality covers every sort value', () {
    final at = DateTime.utc(2026, 1, 1);
    final a = CatalogCursor(
      id: 'p1',
      name: 'Silk',
      priceMinorUnits: 10000,
      createdAt: at,
    );
    final b = CatalogCursor(
      id: 'p1',
      name: 'Silk',
      priceMinorUnits: 10000,
      createdAt: at,
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.props, [a.id, a.name, a.priceMinorUnits, a.createdAt]);
  });

  test('page value exposes products, hasMore and cursor', () {
    final cursor = const CatalogCursor(id: 'p1');
    final page = CatalogPage(
      products: [_product()],
      hasMore: true,
      nextCursor: cursor,
    );

    expect(page.products.single.id, 'p1');
    expect(page.hasMore, isTrue);
    expect(page.nextCursor, cursor);
    expect(page.props, [page.products, true, cursor]);
  });
}
