import '../../../../core/entities/order.dart';
import '../../../../core/error/result.dart';

/// Abstraction for orders persistence.
///
/// Lives in the domain layer so the presentation Cubit never imports
/// from data. The data layer provides the concrete implementation.
/// Returns [Result] so callers receive errors at this boundary.
abstract interface class OrdersRepository {
  Future<Result<List<Order>>> readOrders();

  /// Customer-initiated cancellation. The server owns ownership, status
  /// and stock rules; the client only forwards the request.
  Future<Result<void>> cancelOrder(String orderId);
}
