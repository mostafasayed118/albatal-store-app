import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';

/// Storefront read port for curated collections (migration 092).
///
/// The home rails take the whole active list in `sort_order`; the
/// collection page takes one collection by id. Both include member
/// products already ordered by the server.
abstract interface class CollectionsPort {
  /// Active collections with their published member products, in the
  /// collection's `sort_order` and each membership's `sort_order`.
  Future<Result<List<CollectionDetail>>> fetchActiveCollections();

  /// One active collection with its ordered members.
  Future<Result<CollectionDetail>> fetchCollection(String collectionId);
}
