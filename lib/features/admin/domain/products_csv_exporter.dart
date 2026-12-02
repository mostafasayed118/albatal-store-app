import 'csv_cell.dart';
import 'entities/admin_catalog.dart';

/// Pure CSV builder for the admin catalog export.
///
/// Mirrors the orders export contract: domain-located, no data-layer
/// imports, every cell formula-guarded via [csvCell], and only fields the
/// read model actually carries (no invented stock or margin columns).
String buildProductsCsv(List<AdminProduct> products) {
  final buffer = StringBuffer(
      'product_id,name,slug,category,price_minor,price_egp,active\n');
  for (final p in products) {
    final cells = [
      csvCell(p.id),
      csvCell(p.name),
      csvCell(p.slug),
      csvCell(p.categoryName),
      csvCell(p.basePrice.minorUnits.toString()),
      csvCell((p.basePrice.minorUnits / 100).toStringAsFixed(2)),
      csvCell(p.isActive ? 'true' : 'false'),
    ];
    buffer.write(cells.join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}

/// Dated so daily exports do not collide in the share sheet.
String productsCsvFileName(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return 'products-$year-$month-$day.csv';
}
