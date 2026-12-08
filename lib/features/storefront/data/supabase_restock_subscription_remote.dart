import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../shared/services/logger.dart';
import '../domain/repositories/restock_subscription_remote.dart';

/// [RestockSubscriptionRemote] over `restock_subscriptions` (migration 094).
///
/// Before the migration is applied every call throws the Postgrest
/// "relation does not exist" error and the decorator keeps the local
/// toggle working — the guest experience is unchanged.
///
/// The response decoder is a top-level pure function so the wire shape
/// is unit-testable without a Supabase stub.
final class SupabaseRestockSubscriptionRemote
    implements RestockSubscriptionRemote {
  SupabaseRestockSubscriptionRemote({required SupabaseClient client})
      : _client = client;

  final SupabaseClient _client;

  String? get _userId => _client.auth.currentUser?.id;

  @override
  Future<Set<String>> readSubscriptions() async {
    final userId = _userId;
    if (userId == null) return const {};
    final rows = await _client
        .from('restock_subscriptions')
        .select('product_id')
        .eq('user_id', userId);
    return parseRestockProductIds(rows);
  }

  @override
  Future<void> subscribe(Set<String> productIds) async {
    final userId = _userId;
    if (userId == null || productIds.isEmpty) return;
    await _client.from('restock_subscriptions').upsert(
      [
        for (final productId in productIds)
          {'user_id': userId, 'product_id': productId},
      ],
      ignoreDuplicates: true,
    );
  }

  @override
  Future<void> unsubscribe(Set<String> productIds) async {
    final userId = _userId;
    if (userId == null || productIds.isEmpty) return;
    await _client
        .from('restock_subscriptions')
        .delete()
        .eq('user_id', userId)
        .inFilter('product_id', productIds.toList());
  }
}

/// Decodes the `restock_subscriptions` rows into product-id strings.
///
/// Anything unexpected (null, non-list, non-map rows, blank ids) is
/// dropped — a malformed server payload must never poison the local set.
Set<String> parseRestockProductIds(dynamic response) {
  if (response is! List) {
    Log.w('restock subscriptions returned unexpected shape; ignoring.');
    return const {};
  }
  return {
    for (final row in response)
      if (row is Map && row['product_id'] is String)
        if ((row['product_id'] as String).isNotEmpty)
          row['product_id'] as String,
  };
}
