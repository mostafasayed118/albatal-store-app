import '../../core/entities/money.dart';

/// One invoice line, decoupled from both the storefront Order and the admin
/// read model so the PDF builder lives in shared code with no feature edge.
final class InvoiceLine {
  const InvoiceLine({
    required this.productName,
    required this.size,
    required this.color,
    required this.quantity,
    required this.unitPrice,
  });

  final String productName;
  final String size;
  final String color;
  final int quantity;
  final Money unitPrice;
}

/// Neutral invoice payload accepted by the PDF builder.
final class InvoiceDocument {
  const InvoiceDocument({
    required this.id,
    required this.placedAt,
    required this.items,
    required this.total,
    this.customerName,
    this.paymentMethod,
  });

  final String id;
  final DateTime placedAt;
  final List<InvoiceLine> items;
  final Money total;
  final String? customerName;
  final String? paymentMethod;
}
