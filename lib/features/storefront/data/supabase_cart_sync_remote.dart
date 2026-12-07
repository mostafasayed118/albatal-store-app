import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../shared/services/logger.dart';
import '../domain/repositories/cart_sync_remote.dart';

/// [CartSyncRemote] over the product-line columns of `cart_items`
/// (migration 095).
///
/// Before the migration is applied every call throws the Postgrest
/// "column does not exist" error and the decorator keeps the local cart
/// working — the guest experience is unchanged.
///
/// The response decoder is a top-level pure function so the wire shape
/// is unit-testable without a Supabase stub.
final class SupabaseCartSyncRemote implements CartSyncRemote {
  SupabaseCartSyncRemote({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  String? get _userId => _client.auth.currentUser?.id;

  @override
  Future<List<CartSyncLine>> pullCart() async {
    final userId = _userId;
    if (userId == null) return const [];
    final rows = await _client
        .from('cart_items')
        .select('product_id, color, length, quantity, sample')
        .eq('user_id', userId)
        .not('product_id', 'is', null);
    return parseCartLines(rows);
  }

  @override
  Future<void> pushCart(List<CartSyncLine> lines) async {
    final userId = _userId;
    if (userId == null) return;
    // Whole-list replace: the local cart is authoritative for this
    // device. Legacy variant rows (product_id NULL) are untouched.
    await _client
        .from('cart_items')
        .delete()
        .eq('user_id', userId)
        .not('product_id', 'is', null);
    if (lines.isEmpty) return;
    await _client.from('cart_items').insert([
      for (final line in lines)
        {
          'user_id': userId,
          'product_id': line.productId,
          'color': line.color,
          'length': line.length,
          'quantity': line.quantity,
          'sample': line.sample,
        },
    ]);
  }
}

/// Decodes `cart_items` rows into [CartSyncLine]s.
///
/// Malformed rows (missing product id, non-int quantity outside 1..99,
/// non-map entries) are dropped: a tampered server row must never break
/// the local cart.
List<CartSyncLine> parseCartLines(dynamic response) {
  if (response is! List) {
    Log.w('cart sync returned unexpected shape; ignoring.');
    return const [];
  }
  final lines = <CartSyncLine>[];
  for (final row in response) {
    if (row is! Map) continue;
    final productId = row['product_id'];
    final quantity = row['quantity'];
    if (productId is! String || productId.isEmpty) continue;
    if (quantity is! int || quantity < 1 || quantity > 99) continue;
    lines.add(CartSyncLine(
      productId: productId,
      color: row['color'] is String ? row['color'] as String : '',
      length: row['length'] is String ? row['length'] as String : '',
      quantity: quantity,
      sample: row['sample'] == true,
    ));
  }
  return lines;
}
