import 'dart:convert';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/invoice/invoice_pdf_builder.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/invoice/invoice_labels.dart';
import 'package:flutter_test/flutter_test.dart';

/// Labels resolved from the active (English) localizations, as the
/// presentation call sites do (P1-14).
final _enLabels = invoiceLabels(AppLocalizationsEn());

AdminOrderItem _item(String name, int qty, int unitMinor) => AdminOrderItem(
      productName: name,
      size: '2m',
      color: 'Emerald',
      quantity: qty,
      unitPrice: Money(unitMinor),
    );

AdminOrder _order({required List<AdminOrderItem> items}) => AdminOrder(
      id: 'ORD-INV-1',
      status: AdminOrderStatus.paid,
      total: const Money(360000),
      placedAt: DateTime.utc(2026, 9, 12),
      customerName: 'Nour Hassan',
      itemCount: items.fold<int>(0, (v, i) => v + i.quantity),
      items: items,
    );

void main() {
  final builder = const InvoicePdfBuilder();

  group('InvoicePdfBuilder (§16)', () {
    test('emits a non-empty PDF document', () async {
      final bytes = await builder.build(
          _order(items: [
            _item('Royal Emerald Silk', 2, 180000),
          ]),
          labels: _enLabels);
      expect(bytes, isNotEmpty);
      // PDF magic header.
      expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]); // %PDF
    });

    test('rejects an order without line items', () async {
      expect(
        () => builder.build(_order(items: const []), labels: _enLabels),
        throwsArgumentError,
      );
    });

    test('multi-line invoices produce larger documents', () async {
      final small = await builder.build(
          _order(items: [
            _item('Silk', 1, 120000),
          ]),
          labels: _enLabels);
      final large = await builder.build(
          _order(items: [
            _item('Silk', 1, 120000),
            _item('Wool', 1, 90000),
            _item('Linen', 1, 80000),
          ]),
          labels: _enLabels);
      expect(large.length, greaterThan(small.length));
    });

    test('embeds the brand logo when bytes are provided', () async {
      final logo = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
        'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );
      final withoutLogo = await builder.build(
          _order(items: [
            _item('Silk', 1, 120000),
          ]),
          labels: _enLabels);
      final withLogo = await builder.build(
        _order(items: [_item('Silk', 1, 120000)]),
        logoPng: logo,
        labels: _enLabels,
      );
      expect(withLogo, isNotEmpty);
      expect(withLogo.length, greaterThan(withoutLogo.length));
    });

    test('builds via the async isolate API (background-isolate path)',
        () async {
      // #9 regression guard: build() spawns Isolate.run internally. Two
      // concurrent invocations exercise independent isolate spawns; the
      // document content is deterministic for a fixed order (only fixed-
      // length timestamps/ids vary per run), so byte lengths must match
      // and every result must carry the %PDF magic header.
      final order = _order(items: [
        _item('Royal Emerald Silk', 2, 180000),
      ]);
      final results = await Future.wait([
        builder.build(order, labels: _enLabels),
        builder.build(order, labels: _enLabels),
      ]);
      for (final bytes in results) {
        expect(bytes, isNotEmpty);
        expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]); // %PDF
      }
      expect(results[0].length, results[1].length);
    });
  });
}
