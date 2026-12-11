import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/address_codec.dart';
import '../../../core/entities/money.dart';
import '../../../core/entities/order.dart';
import '../../../core/entities/product.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/services/logger.dart';
import '../domain/repositories/orders_repository.dart';

/// Supabase-backed orders repository.
///
/// Fetches orders from the `orders` + `order_items` tables. RLS policies
/// (migration 017) restrict rows to the current user or admin, so this
/// repository needs no additional authorization logic.
///
/// Registered in service_locator.dart for ALL builds (a local fallback
/// once made debug builds show an empty orders screen; see the locator
/// comment).
final class SupabaseOrdersRepository implements OrdersRepository {
  SupabaseOrdersRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  /// Upper bound on rows pulled per history fetch (audit P4). The admin
  /// queue already caps at 50; the storefront now matches instead of
  /// pulling unbounded history.
  static const int historyLimit = 50;

  /// Columns fetched for order reads. History and by-id share them so
  /// both surfaces decode the same shape through [_mapOrder].
  static const String _orderColumns = '''
            id, status, subtotal, shipping, total,
            payment_method, address_snapshot, placed_at,
            carrier, tracking_number, refund_needed, cancelled_at,
            order_items(
              product_id, product_name, size, color,
              unit_price, quantity
            )
          ''';

  @override
  Future<Result<List<Order>>> readOrders() async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return const Failure(
            AppError('Not authenticated', code: kFailureNotAuthenticated));
      }

      // Fetch orders with embedded items via a join. Supabase PostgREST
      // returns order_items as an array inside each order row.
      final rows = await _client
          .from('orders')
          .select(_orderColumns)
          .eq('user_id', userId)
          .order('placed_at', ascending: false)
          .limit(historyLimit);

      if (kDebugMode) {
        Log.w('readOrders: got ${rows.length} rows');
      }
      // Total decode (audit P2): rows without a usable id are skipped so
      // one malformed row can never fail the whole history load.
      final orders = rows.map(_mapOrder).whereType<Order>().toList();
      return Success(orders);
    } on Exception catch (e) {
      Log.e('readOrders failed', error: e);
      return Failure(
          AppError('Failed to load orders', cause: e, code: kFailureLoad));
    }
  }

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        return const Failure(
            AppError('Not authenticated', code: kFailureNotAuthenticated));
      }

      // Owner-scoped single-row read: both filters are required, so a
      // missing or foreign-owned id simply returns no row. No history
      // bound applies — an older owned order must still resolve.
      final rows = await _client
          .from('orders')
          .select(_orderColumns)
          .eq('user_id', userId)
          .eq('id', orderId)
          .limit(1);

      if (kDebugMode) {
        Log.w('readOrderById: got ${rows.length} rows');
      }
      // Same total decode as the history read: a missing row, a row
      // without a usable id, or a row for another id can never resolve
      // as the requested invoice.
      final order = rows.isEmpty ? null : _mapOrder(rows.first);
      if (order == null || order.id != orderId) {
        return const Failure(
            AppError('Order not found', code: kFailureNotFound));
      }
      return Success(order);
    } on Exception catch (e) {
      Log.e('readOrderById failed', error: e);
      return Failure(
          AppError('Failed to load order', cause: e, code: kFailureLoad));
    }
  }

  /// Total decode of an order row: every field degrades to the entity
  /// default instead of throwing; rows without a usable `id` return null
  /// so callers skip them (audit P2).
  static Order? _mapOrder(Map<String, dynamic> row) {
    final id = safeString(row, 'id');
    if (id.isEmpty) return null;

    final itemsRaw = row['order_items'];
    // Per-row fail-soft: one bad item never fails the whole order —
    // items without a usable product id are skipped.
    final items = itemsRaw is List
        ? itemsRaw
            .whereType<Map<String, dynamic>>()
            .map(_mapOrderItem)
            .whereType<CartItem>()
            .toList()
        : <CartItem>[];

    final addressRaw = row['address_snapshot'];
    final address = addressRaw is Map
        ? AddressCodec.fromOrderJson(safeMap(addressRaw))
        : null;

    return Order(
      id: id,
      items: items,
      subtotal: Money(safeInt(row, 'subtotal')),
      shipping: Money(safeInt(row, 'shipping')),
      total: Money(safeInt(row, 'total')),
      status: _parseStatus(safeString(row, 'status')),
      placedAt: safeDateTime(row, 'placed_at') ?? DateTime.now(),
      paymentMethod: safeString(row, 'payment_method'),
      address: address,
      carrier: optString(row, 'carrier'),
      trackingNumber: optString(row, 'tracking_number'),
      refundNeeded: safeBool(row, 'refund_needed'),
      cancelledAt: safeDateTime(row, 'cancelled_at'),
    );
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async {
    try {
      final value = await _client.rpc(
        'cancel_order',
        params: {'p_order_id': orderId},
      );
      final map = safeMap(value);
      if (safeBool(map, 'ok')) return const Success(null);
      final serverCode = safeString(map, 'code', fallback: 'cancel_failed');
      final code = switch (serverCode) {
        'not_cancellable' ||
        'already_cancelled' ||
        'cancel_race' =>
          kOrderNotCancellable,
        'order_not_found' => kFailureNotFound,
        'not_authenticated' => kFailureNotAuthenticated,
        _ => kOrderCancelFailed,
      };
      return Failure(AppError('Order could not be cancelled', code: code));
    } on Exception catch (e) {
      Log.e('cancelOrder failed', error: e);
      return Failure(AppError('Order could not be cancelled',
          cause: e, code: kOrderCancelFailed));
    }
  }

  static CartItem? _mapOrderItem(Map<String, dynamic> row) {
    final productId = safeString(row, 'product_id');
    if (productId.isEmpty) return null;
    return CartItem(
      product: Product(
        id: productId,
        name: safeString(row, 'product_name'),
        category: '',
        price: Money(safeInt(row, 'unit_price')),
        imageColor: 0xFF888888,
        sizes: const [],
        colors: const [],
        stock: const {},
      ),
      color: safeString(row, 'color'),
      length: safeString(row, 'size'),
      quantity: safeInt(row, 'quantity'),
    );
  }

  static OrderStatus _parseStatus(String status) =>
      OrderStatus.fromName(status);
}
