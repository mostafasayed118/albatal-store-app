import 'csv_cell.dart';
import 'entities/admin_wholesale_price_entry.dart';

/// Pure CSV builder for the negotiated wholesale price list (078 B2B).
String buildWholesalePricesCsv(List<AdminWholesalePriceEntry> entries) {
  final buffer =
      StringBuffer('product_id,product_name,price_minor,price_egp\n');
  for (final e in entries) {
    buffer.write([
      csvCell(e.productId),
      csvCell(e.productName),
      csvCell(e.priceMinor.toString()),
      csvCell((e.priceMinor / 100).toStringAsFixed(2)),
    ].join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}

String wholesalePricesCsvFileName(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return 'wholesale-prices-$year-$month-$day.csv';
}
