import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/products_csv_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

AdminProduct _product({
  String id = 'p1',
  String name = 'Emerald Silk',
  String slug = 'emerald-silk',
  String category = 'Silk',
  int priceMinor = 90000,
  bool active = true,
}) =>
    AdminProduct(
      id: id,
      name: name,
      slug: slug,
      categoryId: 'cat',
      categoryName: category,
      basePrice: Money(priceMinor),
      isActive: active,
    );

void main() {
  test('exports the fields the read model actually carries', () {
    final csv = buildProductsCsv([_product()]);
    final lines = csv.trim().split(RegExp(r'\r?\n'));

    expect(lines.first,
        'product_id,name,slug,category,price_minor,price_egp,active');
    expect(lines[1], 'p1,Emerald Silk,emerald-silk,Silk,90000,900.00,true');
    expect(csv, endsWith('\n'));
  });

  test('inactive rows are exported with active=false', () {
    final csv = buildProductsCsv([_product(active: false)]);
    expect(csv, contains(',false'));
  });

  test('guards formulas and escapes separators', () {
    final csv = buildProductsCsv([
      _product(name: '=HYPERLINK("x")', category: 'Silk, "Premium"'),
    ]);

    // Leading '=' is neutralized before quoting; quotes double up.
    expect(csv, contains("\"'=HYPERLINK(\"\"x\"\")\""));
    expect(csv, contains('"Silk, ""Premium"""'));
  });

  test('file name is dated', () {
    expect(
        productsCsvFileName(DateTime(2026, 3, 7)), 'products-2026-03-07.csv');
  });
}
