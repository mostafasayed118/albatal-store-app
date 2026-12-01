import '../../../../shared/invoice/invoice_document.dart';
import '../entities/admin_order.dart';

/// Maps the admin read model onto the neutral invoice payload. Kept in the
/// admin domain so the shared PDF builder never imports a feature entity.
InvoiceDocument invoiceDocumentFromAdminOrder(AdminOrder order) =>
    InvoiceDocument(
      id: order.id,
      placedAt: order.placedAt,
      customerName: order.customerName,
      paymentMethod: order.paymentMethod,
      items: [
        for (final item in order.items)
          InvoiceLine(
            productName: item.productName,
            size: item.size,
            color: item.color,
            quantity: item.quantity,
            unitPrice: item.unitPrice,
          ),
      ],
      total: order.total,
    );
