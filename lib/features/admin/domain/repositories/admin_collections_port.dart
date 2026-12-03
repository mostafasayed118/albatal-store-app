import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';

/// Narrow port for curated collection management (migration 092, ISP).
///
/// The admin console lists every collection (including inactive rows),
/// writes the metadata through `admin_upsert_collection`, toggles
/// publish state, and replaces ordered membership transactionally.
abstract interface class AdminCollectionsPort {
  /// All collections, in display order (`sort_order`, then name).
  Future<Result<List<Collection>>> fetchCollections();

  /// Creates ([id] null) or updates a collection and returns its id.
  Future<Result<String>> upsertCollection({
    String? id,
    required String name,
    String? slug,
    String? description,
    String? imageUrl,
    int sortOrder = 0,
    bool isActive = true,
  });

  /// Publishes/unpublishes a collection without re-sending the row.
  Future<Result<void>> setCollectionActive(String id, bool active);

  /// Replaces the collection's membership with [productIds] in that order.
  Future<Result<void>> setCollectionProducts(
      String collectionId, List<String> productIds);

  /// Ordered product ids currently in the collection (edit prefill).
  Future<Result<List<String>>> fetchCollectionProductIds(String collectionId);
}
