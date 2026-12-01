import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'invoice_document.dart';

/// Localized invoice labels. A record keeps the contract structured so tests
/// can assert the exact copy without extracting text from a PDF stream.
typedef InvoiceLabels = ({
  String brandTagline,
  String invoice,
  String order,
  String date,
  String customer,
  String item,
  String size,
  String color,
  String quantity,
  String unitPrice,
  String lineTotal,
  String total,
});

/// Branded invoice PDF generator (feature-batch §16).
///
/// Domain-located (audit Top-5 #5): pure Dart over entities, no platform
/// channels, no network — presentation depends on domain, never on data.
///
/// Pure Dart — no platform channels, no network: fully unit-testable.
/// The document build runs on a background isolate via [Isolate.run] so
/// layout work for large invoices never janks the UI thread; only
/// `printing`'s share/print sheet stays on the main isolate (platform
/// channels must not cross isolates).
///
/// Typography falls back to Helvetica (the pdf package's built-in font)
/// because Montserrat/Inter TTFs would add ~1 MB to the bundle — no
/// asset loading is involved, so nothing has to be pre-fetched on the
/// main side. The emerald/gold brand colours come from DESIGN.md tokens.
final class InvoiceDocumentPdfBuilder {
  const InvoiceDocumentPdfBuilder();

  static const _emerald = PdfColor.fromInt(0xFF064E3B);
  static const _gold = PdfColor.fromInt(0xFF904D00);

  /// Arabic invoices need their own embedded font: the built-in Helvetica
  /// has no Arabic glyphs. The page loads the OFL-licensed font asset and
  /// passes the bytes through; this pure-Dart builder never touches Flutter.
  static bool isRtl(String languageCode) =>
      languageCode.toLowerCase().startsWith('ar');

  static InvoiceLabels labels(String languageCode) => isRtl(languageCode)
      ? (
          brandTagline: 'أقمشة فاخرة',
          invoice: 'فاتورة',
          order: 'رقم الطلب',
          date: 'التاريخ',
          customer: 'العميل',
          item: 'المنتج',
          size: 'المقاس',
          color: 'اللون',
          quantity: 'الكمية',
          unitPrice: 'السعر (ج.م)',
          lineTotal: 'المجموع (ج.م)',
          total: 'الإجمالي',
        )
      : (
          brandTagline: 'Premium Fabrics',
          invoice: 'INVOICE',
          order: 'Order',
          date: 'Date',
          customer: 'Customer',
          item: 'Item',
          size: 'Size',
          color: 'Color',
          quantity: 'Qty',
          unitPrice: 'Unit (EGP)',
          lineTotal: 'Line (EGP)',
          total: 'Total',
        );

  /// Builds the invoice bytes for [order]. Throws [ArgumentError] when
  /// the order has no line items — an invoice without lines is a bug,
  /// not a document.
  ///
  /// The `pdf` construction itself is pure Dart, so it is spawned off
  /// the main isolate with [Isolate.run]. [InvoiceDocument] is an immutable
  /// DTO graph (strings, ints, enums, DateTime) — sendable as-is; no
  /// widgets, controllers, or platform objects cross the boundary.
  Future<Uint8List> build(
    InvoiceDocument document, {
    Uint8List? logoPng,
    Uint8List? arabicFont,
    String languageCode = 'en',
    String? dateLabel,
  }) async {
    if (document.items.isEmpty) {
      throw ArgumentError('invoice requires at least one line item');
    }
    if (isRtl(languageCode) && arabicFont == null) {
      // Fail loudly instead of shipping an Arabic invoice full of tofu boxes.
      throw ArgumentError('Arabic invoices require an embedded Arabic font');
    }
    return Isolate.run(() => buildDocument(
          document,
          logoPng: logoPng,
          arabicFont: arabicFont,
          languageCode: languageCode,
          dateLabel: dateLabel,
        ));
  }

  /// Pure document construction — runs entirely on the background
  /// isolate. Static so the [Isolate.run] closure captures only the
  /// payload, never `this`.
  static Future<Uint8List> buildDocument(InvoiceDocument document,
      {Uint8List? logoPng,
      Uint8List? arabicFont,
      String languageCode = 'en',
      String? dateLabel}) async {
    final rtl = isRtl(languageCode);
    final l = labels(languageCode);
    final logo = logoPng == null ? null : pw.MemoryImage(logoPng);
    final font = arabicFont == null
        ? null
        : pw.Font.ttf(ByteData.sublistView(arabicFont));
    final doc = pw.Document(
      theme:
          font == null ? null : pw.ThemeData.withFont(base: font, bold: font),
    );
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(48),
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header(l, logo, rtl),
            pw.SizedBox(height: 24),
            _meta(document, l, dateLabel),
            pw.SizedBox(height: 16),
            _itemsTable(document, l),
            pw.Spacer(),
            _totals(document, l, rtl),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _header(InvoiceLabels l, pw.MemoryImage? logo, bool rtl) =>
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          if (rtl)
            pw.Text(l.invoice,
                style: const pw.TextStyle(fontSize: 18, color: _emerald)),
          pw.Row(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              if (logo != null) ...[
                pw.Image(logo, height: 52, width: 52),
                pw.SizedBox(width: 12),
              ],
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Al Batal Elite',
                      style: const pw.TextStyle(
                          fontSize: 24,
                          color: _emerald,
                          fontWeight: pw.FontWeight.bold)),
                  pw.Text(l.brandTagline,
                      style: const pw.TextStyle(fontSize: 10, color: _gold)),
                ],
              ),
            ],
          ),
          if (!rtl)
            pw.Text(l.invoice,
                style: const pw.TextStyle(fontSize: 18, color: _emerald)),
        ],
      );

  static pw.Widget _meta(
          InvoiceDocument document, InvoiceLabels l, String? dateLabel) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('${l.order}: ${document.id}'),
          pw.Text(
              '${l.date}: ${dateLabel ?? document.placedAt.toUtc().toIso8601String()}'),
          if (document.customerName != null &&
              document.customerName!.isNotEmpty)
            pw.Text('${l.customer}: ${document.customerName}'),
        ],
      );

  static pw.Widget _itemsTable(InvoiceDocument document, InvoiceLabels l) =>
      pw.TableHelper.fromTextArray(
        headerStyle: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
        headerDecoration: const pw.BoxDecoration(color: _emerald),
        cellStyle: const pw.TextStyle(fontSize: 10),
        headers: [
          l.item,
          l.size,
          l.color,
          l.quantity,
          l.unitPrice,
          l.lineTotal,
        ],
        data: document.items
            .map((item) => [
                  item.productName,
                  item.size,
                  item.color,
                  item.quantity.toString(),
                  item.unitPrice.formatExact(symbol: ''),
                  (item.unitPrice * item.quantity).formatExact(symbol: ''),
                ])
            .toList(),
      );

  static pw.Widget _totals(
          InvoiceDocument document, InvoiceLabels l, bool rtl) =>
      pw.Container(
        alignment: rtl ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
        child: pw.Text(
          '${l.total}: ${document.total.formatExact()}',
          style: const pw.TextStyle(
              fontSize: 14, color: _emerald, fontWeight: pw.FontWeight.bold),
        ),
      );
}
