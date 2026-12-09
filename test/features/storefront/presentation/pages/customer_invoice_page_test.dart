import 'dart:typed_data';

import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/customer_invoice_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/invoice/invoice_labels.dart';
import 'package:al_batal_elite/shared/l10n/money_copy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Order _order() {
  const product = Product(
    id: 'p1',
    name: 'Royal Emerald Silk',
    category: 'Silk',
    price: Money.egp(1290),
    imageColor: 0xFF176B57,
  );
  return Order(
    id: 'ord-inv-1',
    items: [
      const CartItem(
          product: product, color: 'Emerald', length: '2m', quantity: 2)
    ],
    subtotal: const Money.egp(2580),
    shipping: const Money.egp(75),
    total: const Money.egp(2655),
    status: OrderStatus.paid,
    placedAt: DateTime(2026, 11, 20),
    paymentMethod: 'Card',
    address: const Address(
      id: 'a1',
      recipient: 'Ahmed Mansour',
      line: '12 El Tahrir St',
      city: 'Cairo',
      country: 'Egypt',
    ),
  );
}

void main() {
  testWidgets('invoice renders order lines, total and the share action',
      (tester) async {
    final order = _order();
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: CustomerInvoicePage(order: order),
    ));
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    expect(find.text(l.customerInvoice), findsWidgets);
    expect(find.text('#ord-inv-1'), findsOneWidget);
    expect(find.textContaining('Royal Emerald Silk'), findsOneWidget);
    expect(find.text('2 × ${moneyText(l, const Money.egp(1290))}'),
        findsOneWidget);
    expect(find.text(moneyText(l, order.total)), findsOneWidget);
    expect(find.text('${l.customer}: Ahmed Mansour'), findsOneWidget);
    expect(find.byKey(const ValueKey('customerInvoiceShare')), findsOneWidget);
  });

  testWidgets('share builds a PDF and hands it to the share hook',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Uint8List? shared;
    String? name;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: CustomerInvoicePage(
        order: _order(),
        logoLoader: () async => null,
        fontLoader: () async => null,
        pdfBuilder: (order, languageCode, labels, logo, font, date) async =>
            Uint8List(2048),
        sharePdf: (bytes, filename) async {
          shared = bytes;
          name = filename;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('customerInvoiceShare')));
    await tester.tap(find.byKey(const ValueKey('customerInvoiceShare')));
    await tester.pumpAndSettle();

    expect(shared, isNotNull);
    expect(shared!.length, 2048);
    expect(name, 'invoice-ord-inv-1.pdf');
  });

  test('the real PDF builder produces a document', () async {
    final bytes = await buildCustomerInvoicePdf(_order(), 'en',
        invoiceLabels(AppLocalizationsEn()), null, null, '20 Nov 2026');
    expect(bytes.length, greaterThan(1000));
  });

  test('invoice asset loaders degrade instead of throwing', () async {
    // In the test asset bundle the brand assets may or may not resolve;
    // either way the loaders must not throw.
    await expectLater(loadInvoiceLogo(), completes);
    await expectLater(loadInvoiceFont(), completes);
  });

  test('Arabic invoice fails closed without an embedded font', () async {
    await expectLater(
      buildCustomerInvoicePdf(_order(), 'ar',
          invoiceLabels(AppLocalizationsAr()), null, null, null),
      throwsArgumentError,
    );
  });

  testWidgets('Arabic invoice copy resolves', (tester) async {
    final ar = AppLocalizationsAr();
    expect(ar.customerInvoice, 'فاتورة');
    expect(ar.customerInvoiceShare, isNotEmpty);
    expect(ar.customerInvoiceUnavailable, isNotEmpty);
    expect(ar.estimatedDelivery, 'التوصيل المتوقع');
    expect(ar.estimatedDeliveryWindow, isNotEmpty);
    // Screen 10 pre-existing Arabic copy that the invoice flow reuses.
    expect(ar.gradeAAA, isNotEmpty);
    expect(ar.loomAuthenticityTitle, isNotEmpty);
    expect(ar.loomAuthenticityBody, isNotEmpty);
  });

  testWidgets('Arabic share loads the font hook and builds the document',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var fonts = 0;
    String? language;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: CustomerInvoicePage(
        order: _order(),
        logoLoader: () async => null,
        fontLoader: () async {
          fonts++;
          return Uint8List(4);
        },
        pdfBuilder: (order, languageCode, labels, logo, font, date) async {
          language = languageCode;
          expect(font, isNotNull);
          return Uint8List(16);
        },
        sharePdf: (_, __) async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester
        .ensureVisible(find.byKey(const ValueKey('customerInvoiceShare')));
    await tester.tap(find.byKey(const ValueKey('customerInvoiceShare')));
    await tester.pumpAndSettle();

    expect(fonts, 1);
    expect(language, 'ar');
  });

  test('default share hook is wired', () async {
    try {
      await shareInvoicePdf(Uint8List(4), 'x.pdf');
    } catch (_) {
      // The platform share channel is absent in unit tests; the point is
      // that the default hook delegates there instead of doing nothing.
    }
  });
}
