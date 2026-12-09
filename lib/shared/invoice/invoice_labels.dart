import '../../generated/l10n/app_localizations.dart';
import 'invoice_pdf_builder.dart';

/// Resolves the invoice PDF label record from the active localizations
/// (P1-14).
///
/// The document builder is pure Dart and constructs its layout on a
/// background isolate, so it cannot read `BuildContext` localizations
/// itself. Call sites resolve labels on the main isolate (where the
/// locale is known) and pass the record into the builder; the copy
/// lives in the ARB files (`invoice*` keys) with every other string.
InvoiceLabels invoiceLabels(AppLocalizations l10n) => (
      brandTagline: l10n.invoiceBrandTagline,
      invoice: l10n.invoiceTitle,
      order: l10n.invoiceOrderNumber,
      date: l10n.invoiceDate,
      customer: l10n.invoiceCustomer,
      item: l10n.invoiceItem,
      size: l10n.invoiceSize,
      color: l10n.invoiceColor,
      quantity: l10n.invoiceQuantity,
      unitPrice: l10n.invoiceUnitPrice,
      lineTotal: l10n.invoiceLineTotal,
      total: l10n.invoiceGrandTotal,
    );
