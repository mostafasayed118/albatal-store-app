import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/features/storefront/data/collection_mapper.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Migration 092 mappers: a malformed collection row must never fail the
/// whole rails read, and membership order comes from `sort_order`.
void main() {
  final storage = _FakeStorageService();

  test('fromRow maps a well-formed collection row', () {
    final collection = CollectionCodec.fromRow({
      'id': 'c-1',
      'name': 'Summer picks',
      'slug': 'summer-picks',
      'description': 'Light fabrics',
      'image_url': 'https://example.test/cover.jpg',
      'sort_order': 3,
      'is_active': false,
    });

    expect(collection, isNotNull);
    expect(collection!.id, 'c-1');
    expect(collection.name, 'Summer picks');
    expect(collection.slug, 'summer-picks');
    expect(collection.description, 'Light fabrics');
    expect(collection.imageUrl, 'https://example.test/cover.jpg');
    expect(collection.sortOrder, 3);
    expect(collection.isActive, isFalse);
  });

  test('fromRow skips rows without a usable id or name', () {
    expect(CollectionCodec.fromRow(const {}), isNull);
    expect(CollectionCodec.fromRow(const {'id': 'c-1'}), isNull);
    expect(CollectionCodec.fromRow(const {'name': 'Summer'}), isNull);
    expect(
      CollectionCodec.fromRow(const {'id': '', 'name': 'Summer'}),
      isNull,
    );
  });

  test('fromRow degrades mistyped fields instead of throwing', () {
    final collection = CollectionCodec.fromRow(const {
      'id': 'c-1',
      'name': 'Summer',
      'slug': 42,
      'sort_order': 'first',
      'is_active': 'yes',
    });

    expect(collection, isNotNull);
    expect(collection!.slug, '');
    expect(collection.sortOrder, 0);
    // Missing/mistyped publish flag degrades to published: a storefront row
    // without the key must not silently hide a working collection.
    expect(collection.isActive, isTrue);
  });

  test('detailFromRow orders members by membership sort_order', () {
    final detail = CollectionCodec.detailFromRow(
      {
        'id': 'c-1',
        'name': 'Summer',
        'slug': 'summer',
        'sort_order': 1,
        'is_active': true,
        'collection_products': [
          {
            'sort_order': 2,
            'products': _productRow(id: 'p-2', name: 'Second'),
          },
          {
            'sort_order': 1,
            'products': _productRow(id: 'p-1', name: 'First'),
          },
        ],
      },
      storageService: storage,
    );

    expect(detail, isNotNull);
    expect(detail!.collection.id, 'c-1');
    expect(detail.products.map((p) => p.id), ['p-1', 'p-2']);
  });

  test('detailFromRow skips malformed members but keeps the collection', () {
    final detail = CollectionCodec.detailFromRow(
      {
        'id': 'c-1',
        'name': 'Summer',
        'slug': 'summer',
        'collection_products': [
          'not-a-map',
          {'sort_order': 1, 'products': 'not-a-map'},
          {'sort_order': 2, 'products': _productRow(id: 'p-1')},
          {'sort_order': 3, 'products': _productRow(id: '', name: '')},
        ],
      },
      storageService: storage,
    );

    expect(detail, isNotNull);
    expect(detail!.products.map((p) => p.id), ['p-1']);
  });

  test('detailFromRow tolerates a row without the membership embed', () {
    final detail = CollectionCodec.detailFromRow(
      {'id': 'c-1', 'name': 'Summer', 'slug': 'summer'},
      storageService: storage,
    );

    expect(detail, isNotNull);
    expect(detail!.products, isEmpty);
  });

  test('CollectionDetail value equality covers the collection and members', () {
    const collection = Collection(
      id: 'c-1',
      name: 'Summer',
      slug: 'summer',
      sortOrder: 1,
    );
    expect(
      const CollectionDetail(collection: collection),
      const CollectionDetail(collection: collection),
    );
    expect(
      const CollectionDetail(collection: collection),
      isNot(const CollectionDetail(
        collection: Collection(
          id: 'c-2',
          name: 'Winter',
          slug: 'winter',
          sortOrder: 2,
        ),
      )),
    );
  });
}

Map<String, dynamic> _productRow({
  String id = 'p-1',
  String name = 'Silk',
}) =>
    {
      'id': id,
      'name': name,
      'base_price': 129900,
      'categories': {'name': 'Silk'},
      'product_variants': [
        {'size': '2m', 'color': 'Emerald', 'stock': 4},
      ],
      'product_images': const [],
    };

final class _FakeStorageService extends StorageService {
  // client:null — the overrides never touch the network client.
  _FakeStorageService() : super(client: null);

  @override
  String getProductImageUrl(String storagePath) => 'cdn:$storagePath';
}
