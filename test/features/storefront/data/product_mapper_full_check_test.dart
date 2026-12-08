import 'package:al_batal_elite/features/storefront/data/product_mapper.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeStorageService extends StorageService {
  _FakeStorageService() : super(client: null);
  @override
  String getProductImageUrl(String storagePath) => 'cdn:$storagePath';
}

void main() {
  group('ProductCodec.fromRow non-positive prices (full-check P1-13)', () {
    final storage = _FakeStorageService();

    test('base_price zero skips the row instead of rendering free', () {
      expect(
        ProductCodec.fromRow(
          {'id': 'p0', 'name': 'Silk', 'base_price': 0},
          const [],
          storageService: storage,
        ),
        isNull,
      );
    });

    test('base_price negative skips the row instead of throwing', () {
      expect(
        ProductCodec.fromRow(
          {'id': 'p-neg', 'name': 'Silk', 'base_price': -5},
          const [],
          storageService: storage,
        ),
        isNull,
      );
    });

    test('old_price negative degrades to no discount, keeps the row', () {
      final product = ProductCodec.fromRow(
        {'id': 'p1', 'name': 'Silk', 'base_price': 1000, 'old_price': -100},
        const [],
        storageService: storage,
      );
      expect(product, isNotNull);
      expect(product!.oldPrice, isNull);
      expect(product.price.minorUnits, 1000);
    });
  });

  group('FlashSaleCodec strict discount (full-check P2-60/P2-48)', () {
    test('out-of-range discount skips the row', () {
      expect(
        FlashSaleCodec.fromRow({'product_id': 'p1', 'discount_pct': 150}),
        isNull,
      );
      expect(
        FlashSaleCodec.fromRow({'product_id': 'p1', 'discount_pct': 0}),
        isNull,
      );
      expect(
        FlashSaleCodec.fromRow({'product_id': 'p1', 'discount_pct': -5}),
        isNull,
      );
    });

    test('missing discount no longer fabricates a fallback percent', () {
      expect(FlashSaleCodec.fromRow({'product_id': 'p1'}), isNull);
    });

    test('numeric string discount parses', () {
      final sale =
          FlashSaleCodec.fromRow({'product_id': 'p1', 'discount_pct': '20'});
      expect(sale, isNotNull);
      expect(sale!.discountPct, 20);
    });

    test('valid int and double discounts parse clamped by validation', () {
      expect(
        FlashSaleCodec.fromRow({'product_id': 'p1', 'discount_pct': 25})
            ?.discountPct,
        25,
      );
      expect(
        FlashSaleCodec.fromRow({'product_id': 'p2', 'discount_pct': 33.9})
            ?.discountPct,
        33,
      );
    });
  });
}
