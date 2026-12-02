import 'dart:async';

import '../../../../core/entities/product.dart';
import '../../../../core/error/result.dart';

/// Abstraction for cart persistence.
///
/// Lives in the domain layer so the presentation Cubit never imports
/// from data. The data layer provides the concrete implementation.
/// Returns [Result] so callers receive errors at this boundary instead
/// of having to catch exceptions themselves.
abstract interface class CartRepository {
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId);
  Future<Result<void>> writeCart(List<CartItem> items);
}

/// Resolves a persisted cart line's product id. Sync cache hits return
/// directly; a paginated catalog can return a Future that fetches by id.
typedef ProductLookup = FutureOr<Product?> Function(String id);

/// Resolves a whole batch of persisted cart line ids in one call.
///
/// A paginated catalog only has the first page in its synchronous index,
/// so a per-id fallback would issue one network request per cart line.
typedef ProductBatchLookup = FutureOr<List<Product>> Function(
    Iterable<String> ids);

/// Capability for repositories that can resolve all persisted cart ids in
/// one call. Kept separate from [CartRepository] so every existing fake
/// remains valid; callers must type-test for it (the same pattern as
/// [CatalogPagingRepository]). A bare extension would bind statically and
/// never reach the concrete repository.
abstract interface class CartBatchHydration {
  Future<Result<List<CartItem>>> readCartBatched(
    ProductLookup productForId, {
    ProductBatchLookup? productsForIds,
  });
}
