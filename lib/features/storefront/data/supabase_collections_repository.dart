import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/services/logger.dart';
import '../../../../shared/services/storage_service.dart';
import '../domain/repositories/collections_port.dart';
import 'collection_mapper.dart';
import 'product_mapper.dart';

/// Supabase-backed storefront collections (migration 092).
///
/// One nested select returns the collection, its ordered membership and
/// each member's product shape, so a rail does not fan out one query per
/// collection. RLS already limits anon reads to active collections and
/// published member products.
final class SupabaseCollectionsRepository implements CollectionsPort {
  SupabaseCollectionsRepository({
    required SupabaseClient client,
    required StorageService storageService,
  })  : _client = client,
        _storageService = storageService;

  final SupabaseClient _client;
  final StorageService _storageService;

  /// Interpolated (not const): [ProductCodec.productSelect] is the single
  /// source of truth for the product shape every query decodes against.
  static String get _select => '''
        id, name, slug, description, image_url, sort_order, is_active,
        collection_products(sort_order, products(${ProductCodec.productSelect}))
      ''';

  /// A hard bound so the embedded product payload cannot grow without
  /// limit. Active collections are merchandising surfaces; 50 is far above
  /// any real storefront and keeps the response bounded.
  static const int _maxCollections = 50;

  @override
  Future<Result<List<CollectionDetail>>> fetchActiveCollections() =>
      Result.guard(() async {
        final rows = await _client
            .from('collections')
            .select(_select)
            .eq('is_active', true)
            .limit(_maxCollections)
            .order('sort_order')
            .order('name');
        // `rows` is statically List via the typed Postgrest builder.
        if (rows.length >= _maxCollections) {
          // Silent truncation would hide collections from home; at least
          // leave a trace when the bound is reached.
          Log.w('Active collections reached the $_maxCollections cap; '
              'the home rails are truncated.');
        }
        return rows
            .whereType<Map<String, dynamic>>()
            .map((row) => CollectionCodec.detailFromRow(row,
                storageService: _storageService))
            .whereType<CollectionDetail>()
            .toList();
      }, 'Failed to load collections', code: kFailureLoad);

  @override
  Future<Result<CollectionDetail>> fetchCollection(String collectionId) async {
    final result = await Result.guard<CollectionDetail?>(() async {
      final row = await _client
          .from('collections')
          .select(_select)
          .eq('id', collectionId)
          .maybeSingle();
      if (row == null) return null;
      return CollectionCodec.detailFromRow(
        row,
        storageService: _storageService,
      );
    }, 'Failed to load collection', code: kFailureLoad);

    // "No visible row" is a not-found, not a transport failure: RLS
    // hides inactive/missing collections, so the page shows its
    // not-found copy instead of a retry loop.
    return result.when(
      success: (detail) => detail == null
          ? const Failure(
              AppError('Collection not found', code: kFailureNotFound))
          : Success(detail),
      failure: Failure.new,
    );
  }
}
