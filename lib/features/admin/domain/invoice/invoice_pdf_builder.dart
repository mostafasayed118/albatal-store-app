import 'dart:typed_data';

import '../../../../shared/invoice/invoice_pdf_builder.dart';
import '../entities/admin_order.dart';
import 'admin_invoice_document.dart';

export '../../../../shared/invoice/invoice_pdf_builder.dart' show InvoiceLabels;

/// Admin facade over the shared document builder. Keeps the admin call
/// sites and tests on the [AdminOrder] API while the PDF code lives in
/// shared code with no feature edge.
final class InvoicePdfBuilder {
  const InvoicePdfBuilder();

  static bool isRtl(String languageCode) =>
      InvoiceDocumentPdfBuilder.isRtl(languageCode);

  /// [labels] is resolved by the caller from the active localizations
  /// (`invoiceLabels`, P1-14) and forwarded to the shared builder.
  Future<Uint8List> build(
    AdminOrder order, {
    required InvoiceLabels labels,
    Uint8List? logoPng,
    Uint8List? arabicFont,
    String languageCode = 'en',
    String? dateLabel,
  }) =>
      const InvoiceDocumentPdfBuilder().build(
        invoiceDocumentFromAdminOrder(order),
        labels: labels,
        logoPng: logoPng,
        arabicFont: arabicFont,
        languageCode: languageCode,
        dateLabel: dateLabel,
      );
}
