import '../../../../core/entities/order.dart';
import '../../../../core/error/result.dart';

/// Abstraction for orders persistence.
///
/// Lives in the domain layer so the presentation Cubit never imports
/// from data. The data layer provides the concrete implementation.
/// Returns [Result] so callers receive errors at this boundary.
abstract interface class OrdersRepository {
  Future<Result<List<Order>>> readOrders();

  /// Resolves one owned order by id (the invoice route).
  ///
  /// History bounds do not apply here: an owned order older than the
  /// [readOrders] cutoff must still resolve. Returns a [Failure] when
  /// the order is missing or not owned, when the stored row cannot be
  /// decoded to the requested id, or when there is no signed-in user.
  Future<Result<Order>> readOrderById(String orderId);

  /// Customer-initiated cancellation. The server owns ownership, status
  /// and stock rules; the client only forwards the request.
  Future<Result<void>> cancelOrder(String orderId);
}
