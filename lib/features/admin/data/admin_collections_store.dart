import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../../../core/utils/safe_parse.dart';
import '../domain/repositories/admin_collections_port.dart';

/// Collection management for [SupabaseAdminRepository] (migration 092).
///
/// Reads use the admin SELECT policies so unpublished collections stay
/// editable; every write goes through a SECURITY DEFINER RPC behind
/// `assert_admin()`. The facade keeps the [AdminRepository] surface and
/// delegates here unchanged.
final class SupabaseAdminCollections implements AdminCollectionsPort {
  SupabaseAdminCollections({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  static const _collectionColumns =
      'id, name, slug, description, image_url, sort_order, is_active';

  @override
  Future<Result<List<Collection>>> fetchCollections() => Result.guard(() async {
        final rows = await _client
            .from('collections')
            .select(_collectionColumns)
            .order('sort_order')
            .order('name');
        // `rows` is statically List via the typed Postgrest builder.
        return rows
            .whereType<Map<String, dynamic>>()
            .map(_collectionFromRow)
            .whereType<Collection>()
            .toList();
      }, 'Failed to fetch collections', code: kFailureLoad);

  @override
  Future<Result<String>> upsertCollection({
    String? id,
    required String name,
    String? slug,
    String? description,
    String? imageUrl,
    int sortOrder = 0,
    bool isActive = true,
  }) {
    // Client-side guard (batch1 pattern): a blank name can never become a
    // row, so fail fast with the same boundary code instead of a round-trip.
    if (name.trim().isEmpty) {
      return Future.value(const Failure(
          AppError('Failed to save collection', code: kFailureSave)));
    }
    return Result.guard<String>(() async {
      final res = await _client.rpc('admin_upsert_collection', params: {
        'p_id': id,
        'p_name': name,
        'p_slug': slug,
        'p_description': description,
        'p_image_url': imageUrl,
        'p_sort_order': sortOrder,
        'p_is_active': isActive,
      });
      if (res is! String || res.isEmpty) {
        // Protocol violation, same shape as the category/product upserts:
        // the RPC contract is "returns the collection id".
        throw StateError('admin_upsert_collection returned no id');
      }
      return res;
    }, 'Failed to save collection', code: kFailureSave);
  }

  @override
  Future<Result<void>> setCollectionActive(String id, bool active) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_set_collection_active', params: {
          'p_id': id,
          'p_is_active': active,
        });
      }, 'Failed to update collection', code: kFailureSave);

  @override
  Future<Result<void>> setCollectionProducts(
          String collectionId, List<String> productIds) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_set_collection_products', params: {
          'p_collection_id': collectionId,
          'p_product_ids': productIds,
        });
      }, 'Failed to save collection products', code: kFailureSave);

  @override
  Future<Result<List<String>>> fetchCollectionProductIds(String collectionId) =>
      Result.guard(() async {
        final rows = await _client
            .from('collection_products')
            .select('product_id, sort_order')
            .eq('collection_id', collectionId)
            .order('sort_order');
        // `rows` is statically List via the typed Postgrest builder.
        return rows
            .whereType<Map<String, dynamic>>()
            .map((row) => optString(row, 'product_id'))
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toList();
      }, 'Failed to load collection products', code: kFailureLoad);
}

/// Maps one `collections` row. Returns null for id/name-less rows so a
/// malformed row never fails the whole list.
Collection? _collectionFromRow(Map<String, dynamic> row) {
  final id = optString(row, 'id');
  final name = optString(row, 'name');
  if (id == null || id.isEmpty || name == null || name.isEmpty) return null;
  return Collection(
    id: id,
    name: name,
    slug: optString(row, 'slug') ?? '',
    sortOrder: optInt(row, 'sort_order') ?? 0,
    isActive: safeBool(row, 'is_active', fallback: true),
    description: optString(row, 'description'),
    imageUrl: optString(row, 'image_url'),
  );
}
