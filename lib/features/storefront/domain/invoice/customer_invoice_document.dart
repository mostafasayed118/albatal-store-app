import '../../../../core/entities/order.dart';
import '../../../../shared/invoice/invoice_document.dart';

/// Maps the customer's own Order snapshot onto the neutral invoice payload.
/// Values come from the placed order, never recomputed from the catalog.
InvoiceDocument invoiceDocumentFromOrder(Order order) => InvoiceDocument(
      id: order.id,
      placedAt: order.placedAt,
      customerName: order.address?.recipient,
      paymentMethod: order.paymentMethod,
      items: [
        for (final item in order.items)
          InvoiceLine(
            productName: item.product.name,
            size: item.length,
            color: item.color,
            quantity: item.quantity,
            unitPrice: item.product.price,
          ),
      ],
      total: order.total,
    );
