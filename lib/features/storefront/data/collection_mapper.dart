import '../../../core/entities/collection.dart';
import '../../../core/entities/product.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/services/storage_service.dart';
import 'product_mapper.dart';

/// Fail-soft mappers for the collections feature (migration 092).
///
/// A malformed collection row is skipped instead of failing the whole
/// list; a malformed product inside a collection is skipped without
/// dropping the collection or its other members.
extension CollectionCodec on Collection {
  /// Maps one `collections` row. Returns null when the row has no usable
  /// id or name (the list skips it).
  static Collection? fromRow(Map<String, dynamic> row) {
    final id = safeString(row, 'id');
    final name = safeString(row, 'name');
    if (id.isEmpty || name.isEmpty) return null;
    return Collection(
      id: id,
      name: name,
      slug: safeString(row, 'slug'),
      sortOrder: safeInt(row, 'sort_order'),
      // Missing key degrades to published: storefront rows always carry
      // it (the query filters on it), and a decoded cache row without it
      // must not silently hide a working collection.
      isActive: safeBool(row, 'is_active', fallback: true),
      description: optString(row, 'description'),
      imageUrl: optString(row, 'image_url'),
    );
  }

  /// Maps a collection row with its `collection_products` embed (each
  /// member row carries `sort_order` and a `products` row).
  static CollectionDetail? detailFromRow(
    Map<String, dynamic> row, {
    required StorageService storageService,
  }) {
    final collection = fromRow(row);
    if (collection == null) return null;

    final memberRows = row['collection_products'];
    if (memberRows is! List) {
      return CollectionDetail(collection: collection);
    }

    final products = memberRows.whereType<Map<String, dynamic>>().toList()
      ..sort((a, b) =>
          safeInt(a, 'sort_order').compareTo(safeInt(b, 'sort_order')));

    final decoded = <Product>[];
    for (final member in products) {
      final productRow = member['products'];
      if (productRow is! Map<String, dynamic>) continue;
      final variantRows = productRow['product_variants'] is List
          ? (productRow['product_variants'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
          : <Map<String, dynamic>>[];
      final product = ProductCodec.fromRow(
        productRow,
        variantRows,
        storageService: storageService,
      );
      if (product != null) decoded.add(product);
    }

    return CollectionDetail(collection: collection, products: decoded);
  }
}
