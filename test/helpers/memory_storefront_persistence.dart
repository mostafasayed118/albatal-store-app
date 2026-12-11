import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/storefront_persistence.dart'
    show OrderCodec;
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';

/// In-memory test double for the storefront persistence layer.
///
/// Implements the three repository interfaces directly (no internal
/// [LocalStorefrontPersistence] delegate) and returns [Success] for
/// every operation — the in-memory store cannot fail, so no [Failure]
/// path is exercised. Use this in cubit tests that need a working
/// persistence double without touching SharedPreferences.
///
/// Lives in `test/` so it never ships in the production binary.
final class MemoryStorefrontPersistence
    implements CartRepository, WishlistRepository, OrdersRepository {
  List<Map<String, Object>> cartLines = [];
  Set<String> wishlistIds = {};
  List<Map<String, Object?>> orderRecords = [];

  @override
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId) async {
    final items = <CartItem>[];
    for (final line in cartLines) {
      final product = await productForId(line['productId'] as String? ?? '');
      if (product == null) continue;
      items.add(CartItem(
        product: product,
        color: line['color']! as String,
        length: line['length']! as String,
        quantity: line['quantity']! as int,
      ));
    }
    return Success(items);
  }

  @override
  Future<Result<Set<String>>> readWishlist() async => Success({...wishlistIds});

  @override
  Future<Result<void>> writeCart(List<CartItem> items) async {
    cartLines = items
        .map((item) => <String, Object>{
              'productId': item.product.id,
              'color': item.color,
              'length': item.length,
              'quantity': item.quantity,
            })
        .toList();
    return const Success(null);
  }

  @override
  Future<Result<void>> writeWishlist(Set<String> ids) async {
    wishlistIds = {...ids};
    return const Success(null);
  }

  @override
  Future<Result<List<Order>>> readOrders() async =>
      Success(orderRecords.map(OrderCodec.decode).whereType<Order>().toList());

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    final orders = orderRecords.map(OrderCodec.decode).whereType<Order>();
    for (final order in orders) {
      if (order.id == orderId) return Success(order);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async => const Success(null);
}
