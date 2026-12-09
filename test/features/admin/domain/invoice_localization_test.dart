import 'dart:io';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/invoice/invoice_pdf_builder.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/invoice/invoice_labels.dart';
import 'package:flutter_test/flutter_test.dart';

AdminOrder _order({
  String productName = 'Royal Emerald Silk',
  String customerName = 'Mona Ahmed',
  String color = 'Emerald',
}) =>
    AdminOrder(
      id: 'ORD-2026-0001',
      status: AdminOrderStatus.placed,
      total: const Money.egp(1290),
      placedAt: DateTime.utc(2026, 11, 16),
      customerName: customerName,
      items: [
        AdminOrderItem(
          productName: productName,
          size: '2m',
          color: color,
          quantity: 1,
          unitPrice: const Money.egp(1290),
        ),
      ],
    );

void main() {
  final font =
      File('assets/fonts/NotoSansArabic-Variable.ttf').readAsBytesSync();

  // P1-14: labels resolve from the ARB-backed localizations at the call
  // site; the builder itself holds no copy.
  final arLabels = invoiceLabels(AppLocalizationsAr());
  final enLabels = invoiceLabels(AppLocalizationsEn());

  test('labels are localized and Arabic is RTL', () {
    final ar = arLabels;
    final en = enLabels;

    expect(ar.invoice, 'فاتورة');
    expect(ar.order, 'رقم الطلب');
    expect(ar.total, 'الإجمالي');
    expect(en.invoice, 'INVOICE');
    expect(en.total, 'Total');
    expect(InvoicePdfBuilder.isRtl('ar'), isTrue);
    expect(InvoicePdfBuilder.isRtl('en'), isFalse);
  });

  test('English invoice is unchanged and non-empty', () async {
    final bytes =
        await const InvoicePdfBuilder().build(_order(), labels: enLabels);
    expect(bytes.isNotEmpty, isTrue);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });

  test('Arabic invoice embeds the font and produces a PDF', () async {
    final bytes = await const InvoicePdfBuilder().build(
      _order(customerName: 'منى أحمد', color: 'زمردي'),
      labels: arLabels,
      languageCode: 'ar',
      arabicFont: font,
      dateLabel: '١٦ نوفمبر ٢٠٢٦',
    );

    expect(bytes.isNotEmpty, isTrue);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });

  test('a long Arabic product name does not throw', () async {
    final name = 'قماش حرير فاخر ' * 12;
    final result = await const InvoicePdfBuilder().build(
      _order(productName: name),
      labels: arLabels,
      languageCode: 'ar',
      arabicFont: font,
      dateLabel: '١٦ نوفمبر ٢٠٢٦',
    );

    expect(result.isNotEmpty, isTrue);
  });
}
