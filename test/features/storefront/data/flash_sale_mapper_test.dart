import 'package:al_batal_elite/features/storefront/data/product_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FlashSaleCodec.fromRow (audit P3)', () {
    test('maps a full server row', () {
      final sale = FlashSaleCodec.fromRow({
        'id': 'flash-1',
        'product_id': 'p1',
        'discount_pct': 15,
        'starts_at': '2026-08-24T00:00:00Z',
        'ends_at': '2026-08-25T00:00:00Z',
        'is_active': true,
      });

      expect(sale, isNotNull);
      expect(sale!.productId, 'p1');
      expect(sale.discountPct, 15);
      expect(sale.endsAt, DateTime.parse('2026-08-25T00:00:00Z'));
    });

    test('accepts legacy camelCase keys', () {
      final sale = FlashSaleCodec.fromRow({
        'product_id': 'p2',
        'discountPct': 22,
        'endsAt': '2026-08-26T00:00:00Z',
      });

      expect(sale, isNotNull);
      expect(sale!.productId, 'p2');
      expect(sale.discountPct, 22);
      expect(sale.endsAt, DateTime.parse('2026-08-26T00:00:00Z'));
    });

    test('skips the row when discount is absent (no fabricated fallback)', () {
      // Full-check P2-60: a row without a usable percent must not render
      // an invented discount badge; callers skip null rows.
      expect(FlashSaleCodec.fromRow({'product_id': 'p3'}), isNull);
    });

    test('returns null when product_id is missing or empty', () {
      expect(FlashSaleCodec.fromRow({'discount_pct': 10}), isNull);
      expect(FlashSaleCodec.fromRow({'product_id': '', 'discount_pct': 10}),
          isNull);
    });

    test('garbage ends_at degrades to null on a valid row', () {
      final sale = FlashSaleCodec.fromRow({
        'product_id': 'p5',
        'discount_pct': 20,
        'ends_at': 'not-a-date',
      });

      expect(sale, isNotNull);
      expect(sale!.discountPct, 20);
      expect(sale.endsAt, isNull);
    });

    test('never throws on garbage values; unusable discount skips the row', () {
      final sale = FlashSaleCodec.fromRow({
        'product_id': 'p4',
        'discount_pct': 'half-off',
        'ends_at': 'not-a-date',
      });

      expect(sale, isNull);
    });
  });
}
