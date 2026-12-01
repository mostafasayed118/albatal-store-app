import 'package:al_batal_elite/features/admin/domain/categories_csv_exporter.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_wholesale_price_entry.dart';
import 'package:al_batal_elite/features/admin/domain/wholesale_prices_csv_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('categories export carries id, name and publish state', () {
    final csv = buildCategoriesCsv(const [
      AdminCategory(id: 'c1', name: 'Silk', isActive: true),
      AdminCategory(id: 'c2', name: 'Velvet', isActive: false),
    ]);
    final lines = csv.trim().split(RegExp(r'\r?\n'));

    expect(lines.first, 'category_id,name,active');
    expect(lines[1], 'c1,Silk,true');
    expect(lines[2], 'c2,Velvet,false');
    expect(categoriesCsvFileName(DateTime(2026, 12, 2)),
        'categories-2026-12-02.csv');
  });

  test('categories export guards formulas', () {
    final csv = buildCategoriesCsv(const [
      AdminCategory(id: 'c1', name: '=SUM(A1)', isActive: true),
    ]);
    expect(csv, contains("'=SUM(A1)"));
  });

  test('wholesale export carries minor and major prices', () {
    final csv = buildWholesalePricesCsv(const [
      AdminWholesalePriceEntry(
          productId: 'p1', productName: 'Silk', priceMinor: 15000),
    ]);
    final lines = csv.trim().split(RegExp(r'\r?\n'));

    expect(lines.first, 'product_id,product_name,price_minor,price_egp');
    expect(lines[1], 'p1,Silk,15000,150.00');
    expect(wholesalePricesCsvFileName(DateTime(2026, 1, 3)),
        'wholesale-prices-2026-01-03.csv');
  });

  test('wholesale export escapes separators in product names', () {
    final csv = buildWholesalePricesCsv(const [
      AdminWholesalePriceEntry(
          productId: 'p1', productName: 'Silk, "Premium"', priceMinor: 100),
    ]);
    expect(csv, contains('"Silk, ""Premium"""'));
  });
}
