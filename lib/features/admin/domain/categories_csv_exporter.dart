import 'csv_cell.dart';
import 'entities/admin_catalog.dart';

/// Pure CSV builder for the admin categories export.
String buildCategoriesCsv(List<AdminCategory> categories) {
  final buffer = StringBuffer('category_id,name,active\n');
  for (final c in categories) {
    buffer.write([
      csvCell(c.id),
      csvCell(c.name),
      csvCell(c.isActive ? 'true' : 'false'),
    ].join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}

String categoriesCsvFileName(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return 'categories-$year-$month-$day.csv';
}
