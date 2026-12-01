import 'csv_cell.dart';
import 'entities/admin_order.dart';

/// Pure CSV builder for the admin orders export (feature-batch §14).
///
/// Domain-located (audit Top-5 #5): pure function over entities, no
/// Supabase imports — presentation depends on domain, never on data.
///
/// Security: every cell passes the shared formula-injection guard in
/// [csvCell] — values starting with `=`, `+`, `-`, `@`, TAB or CR are
/// prefixed with a single quote so spreadsheet apps treat them as text.
String buildOrdersCsv(List<AdminOrder> orders) {
  final buffer = StringBuffer(
      'order_id,placed_at,status,items,total_minor,customer_name\n');
  for (final o in orders) {
    final cells = [
      csvCell(o.id),
      csvCell(o.placedAt.toUtc().toIso8601String()),
      csvCell(o.status.name),
      csvCell((o.itemCount ?? 0).toString()),
      csvCell(o.total.minorUnits.toString()),
      csvCell(o.customerName ?? ''),
    ];
    buffer.write(cells.join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}

/// File name the export is shared under (§14).
///
/// Dated so an admin who exports daily gets distinguishable attachments
/// instead of a stream of identically-named `orders.csv` files.
String ordersCsvFileName(DateTime now) {
  final year = now.year.toString().padLeft(4, '0');
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return 'orders-$year-$month-$day.csv';
}
