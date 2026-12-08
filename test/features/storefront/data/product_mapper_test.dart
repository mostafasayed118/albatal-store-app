import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/data/product_mapper.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared product select includes every row-mapped fabric field', () {
    expect(
      ProductCodec.productSelect,
      contains('width_cm, gsm, sell_by_length, min_cut_meters, color_name'),
    );
    expect(
      ProductCodec.productSelect,
      contains('product_images(storage_path, sort_order, alt_text)'),
    );
  });

  test('encode/decode preserves every product field', () {
    const product = Product(
      id: 'silk-1',
      name: 'Silk',
      category: 'Silk',
      price: Money(129900),
      oldPrice: Money(149900),
      imageColor: 0xff123456,
      imageAsset: 'assets/images/silk.svg',
      images: ['https://example.test/1'],
      imageAlts: {'https://example.test/1': 'Close-up of the hem'},
      description: 'description',
      composition: 'silk',
      care: 'dry clean',
      widthCm: 150,
      gsm: 95,
      sellByLength: true,
      minCutMeters: 0.5,
      origin: 'Egypt',
      sizes: ['2m'],
      colors: ['Emerald'],
      stock: {'Emerald-2m': 4},
      rating: 4.5,
      reviewCount: 12,
    );

    final decoded = ProductCodec.decode(ProductCodec.encode(product));
    expect(decoded, product);
    expect(decoded!.price.minorUnits, 129900);
    expect(decoded.oldPrice!.minorUnits, 149900);
    // §10 cut-length commerce fields must survive the cache round-trip
    // (v5 audit: the codec previously dropped all four while claiming
    // full fidelity, so offline-restored products lost sell-by-length).
    expect(decoded.widthCm, 150);
    expect(decoded.gsm, 95);
    expect(decoded.sellByLength, isTrue);
    expect(decoded.minCutMeters, 0.5);
  });

  test('decode degrades mistyped §10 fields instead of throwing', () {
    final decoded = ProductCodec.decode({
      'id': 'silk-1',
      'widthCm': 'wide',
      'gsm': true,
      'sellByLength': 'yes',
      'minCutMeters': 'half',
    });
    expect(decoded, isNotNull);
    expect(decoded!.widthCm, isNull);
    expect(decoded.gsm, isNull);
    expect(decoded.sellByLength, isFalse);
    expect(decoded.minCutMeters, isNull);
  });

  test('decode returns null for a corrupt cache entry without an id', () {
    expect(ProductCodec.decode(const {}), isNull);
    expect(ProductCodec.decode({'id': '', 'name': 'Silk'}), isNull);
  });

  test('fromRow returns null for a row without id or name', () {
    final storage = _FakeStorageService();
    expect(
      ProductCodec.fromRow(
        {'id': '', 'name': 'Silk', 'base_price': 1},
        const [],
        storageService: storage,
      ),
      isNull,
    );
    expect(
      ProductCodec.fromRow(
        {'id': 'p1', 'name': '', 'base_price': 1},
        const [],
        storageService: storage,
      ),
      isNull,
    );
  });

  test(
      'fromRow degrades malformed variants and price types instead of '
      'throwing', () {
    // Full-check P1-13: a non-numeric (zero) base_price now skips the row
    // instead of rendering a free product; that case is covered in
    // product_mapper_full_check_test.dart. This test keeps a valid price
    // so the variant/category degradation below stays exercised.
    final product = ProductCodec.fromRow(
      {
        'id': 'p1',
        'name': 'Cotton',
        'base_price': 50000,
        'categories': 'garbage',
      },
      [
        {'size': '', 'color': 'Ruby', 'stock': 3},
        {'size': 'M', 'color': 'Emerald', 'stock': 'lots'},
      ],
      storageService: _FakeStorageService(),
    );

    expect(product, isNotNull);
    expect(product!.price.minorUnits, 50000);
    expect(product.category, '');
    expect(product.sizes, ['M']);
    expect(product.colors, ['Emerald']);
    expect(product.stock, {'Emerald-M': 0});
  });

  test('fromRow derives sorted variants and deterministically sorted images',
      () {
    final product = ProductCodec.fromRow(
      {
        'id': 'p1',
        'name': 'Cotton',
        'base_price': 50000,
        'old_price': null,
        'description': null,
        'composition': null,
        'care': null,
        'origin': null,
        'review_count': 0,
        'categories': {'name': 'Cotton'},
        'product_images': [
          {'storage_path': 'z-last.svg', 'sort_order': 2},
          {'storage_path': 'b-tied.svg', 'sort_order': 1},
          {'storage_path': 'a-tied.svg', 'sort_order': 1},
          {'storage_path': 'first.svg', 'sort_order': 0},
        ],
      },
      [
        {'size': 'XL', 'color': 'Ruby', 'stock': 3},
        {'size': 'M', 'color': 'Emerald', 'stock': 4},
        {'size': 'S', 'color': 'Ruby', 'stock': 5},
        {'size': 'M', 'color': 'Emerald', 'stock': 6},
      ],
      storageService: _FakeStorageService(),
    )!;

    expect(product.sizes, ['M', 'S', 'XL']);
    expect(product.colors, ['Emerald', 'Ruby']);
    expect(product.stock['Emerald-M'], 6);
    expect(product.stock['Ruby-S'], 5);
    expect(product.stock['Ruby-XL'], 3);
    expect(
      product.images,
      ['cdn:first.svg', 'cdn:a-tied.svg', 'cdn:b-tied.svg', 'cdn:z-last.svg'],
    );
    expect(product.category, 'Cotton');
    expect(product.price.minorUnits, 50000);
  });

  test('fromRow keys alt text by render URL and skips blank captions', () {
    final product = ProductCodec.fromRow(
      {
        'id': 'p1',
        'name': 'Cotton',
        'base_price': 50000,
        'categories': {'name': 'Cotton'},
        'product_images': [
          {
            'storage_path': 'first.svg',
            'sort_order': 0,
            'alt_text': '  Close-up of the hem  ',
          },
          {'storage_path': 'second.svg', 'sort_order': 1, 'alt_text': '   '},
          {'storage_path': 'third.svg', 'sort_order': 2, 'alt_text': null},
        ],
      },
      const [],
      storageService: _FakeStorageService(),
    )!;

    expect(product.imageAlts, {'cdn:first.svg': 'Close-up of the hem'});
    expect(product.imageAltFor('cdn:first.svg'), 'Close-up of the hem');
    expect(product.imageAltFor('cdn:second.svg'), isNull);
    expect(product.imageAltFor(null), isNull);
  });

  test('fromRow maps products.color_name (AUD-011); absent degrades to null',
      () {
    final storage = _FakeStorageService();
    final withName = ProductCodec.fromRow(
      {
        'id': 'p1',
        'name': 'Silk',
        'base_price': 50000,
        'color_name': 'Royal Emerald',
      },
      const [],
      storageService: storage,
    )!;
    expect(withName.colorName, 'Royal Emerald');

    final withoutName = ProductCodec.fromRow(
      {
        'id': 'p2',
        'name': 'Cotton',
        'base_price': 10000,
        'color_name': 42, // mistyped column degrades to null (total decode)
      },
      const [],
      storageService: storage,
    )!;
    expect(withoutName.colorName, isNull);
  });

  test('encode/decode round-trips colorName (AUD-011)', () {
    const product = Product(
      id: 'silk-1',
      name: 'Silk',
      category: 'Silk',
      price: Money(129900),
      imageColor: 0xff123456,
      colorName: 'Royal Emerald',
    );
    final decoded = ProductCodec.decode(ProductCodec.encode(product))!;
    expect(decoded.colorName, 'Royal Emerald');

    // Caches written by pre-062 builds carry no colorName key.
    final legacy = ProductCodec.decode({
      'id': 'silk-1',
      'name': 'Silk',
      'category': 'Silk',
      'price': 129900,
      'imageColor': 0xff123456,
    })!;
    expect(legacy.colorName, isNull);
  });
}

final class _FakeStorageService extends StorageService {
  // client:null — the override never touches the network client.
  _FakeStorageService() : super(client: null);
  @override
  String getProductImageUrl(String storagePath) => 'cdn:$storagePath';
}
