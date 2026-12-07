import '../../../core/entities/product.dart';
import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../../../shared/services/logger.dart';
import '../domain/repositories/auth_session_port.dart';
import '../domain/repositories/cart_repository.dart';
import '../domain/repositories/cart_sync_remote.dart';

/// [CartRepository] with cloud sync (migration 095).
///
/// Decorator over the local repository: guests (no session) behave
/// byte-identically to [local] — the sync path only engages when
/// [session] reports a signed-in user.
///
/// - `readCart`/`readCartBatched`: reads locally, then pulls the server
///   cart. A non-empty server cart is union-merged (server wins per
///   line), re-pushed, persisted locally and returned. An empty server
///   cart is seeded from the local one. Any remote failure logs and
///   falls back to the local cart.
/// - `writeCart`: writes locally first (offline source of truth), then
///   pushes best-effort when signed in. A remote failure surfaces as
///   [kFailureSave] so the UI can warn sync is pending; the local copy
///   is intact and the next read heals the server.
final class SupabaseCartRepository
    implements CartRepository, CartBatchHydration {
  SupabaseCartRepository({
    required CartRepository local,
    required CartSyncRemote remote,
    required AuthSessionPort session,
  })  : _local = local,
        _remote = remote,
        _session = session;

  final CartRepository _local;
  final CartSyncRemote _remote;
  final AuthSessionPort _session;

  bool get _signedIn => _session.currentUserEmail() != null;

  @override
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId) async {
    final local = await _local.readCart(productForId);
    if (!_signedIn) return local;
    final localItems = _itemsOf(local);
    if (localItems == null) return local;
    return _sync(localItems, (lines) async {
      final items = <CartItem>[];
      for (final line in lines) {
        final product = await productForId(line.productId);
        if (product != null) items.add(_toItem(line, product));
      }
      return items;
    });
  }

  @override
  Future<Result<List<CartItem>>> readCartBatched(
    ProductLookup productForId, {
    ProductBatchLookup? productsForIds,
  }) async {
    final batch =
        _local is CartBatchHydration ? _local as CartBatchHydration : null;
    final local = batch != null
        ? await batch.readCartBatched(productForId,
            productsForIds: productsForIds)
        : await _local.readCart(productForId);
    if (!_signedIn) return local;
    final localItems = _itemsOf(local);
    if (localItems == null) return local;
    return _sync(localItems, (lines) async {
      final resolved = <String, Product>{};
      if (productsForIds != null && lines.isNotEmpty) {
        for (final p
            in await productsForIds(lines.map((l) => l.productId).toSet())) {
          resolved[p.id] = p;
        }
      }
      final items = <CartItem>[];
      for (final line in lines) {
        final product =
            resolved[line.productId] ?? await productForId(line.productId);
        if (product != null) items.add(_toItem(line, product));
      }
      return items;
    });
  }

  @override
  Future<Result<void>> writeCart(List<CartItem> items) async {
    final local = await _local.writeCart(items);
    if (local is Failure) return local;
    if (!_signedIn) return local;
    try {
      await _remote.pushCart(_linesOf(items));
      return local;
    } on Exception catch (e, st) {
      Log.w('cart push failed; will retry on next read.',
          category: LogCategory.network, error: e);
      return Failure(AppError(
        'Cart saved on this device; sync pending.',
        cause: e,
        stackTrace: st,
        code: kFailureSave,
      ));
    }
  }

  /// Shared pull/merge/persist path. [resolve] turns merged wire lines
  /// into presentation items (dropping ids the catalog cannot resolve).
  Future<Result<List<CartItem>>> _sync(
    List<CartItem> localItems,
    Future<List<CartItem>> Function(List<CartSyncLine>) resolve,
  ) async {
    try {
      final remoteLines = await _remote.pullCart();
      if (remoteLines.isEmpty) {
        await _remote.pushCart(_linesOf(localItems));
        return Success(localItems);
      }
      final merged = _merge(localItems, remoteLines);
      final resolved = await resolve(merged);
      // Push the merged wire set (not the resolved subset) so a line the
      // catalog cannot resolve right now is not deleted from the server.
      await _remote.pushCart(merged);
      final persisted = await _local.writeCart(resolved);
      return switch (persisted) {
        Success() => Success(resolved),
        Failure(:final error) => Failure(error),
      };
    } on Exception catch (e) {
      Log.w('cart sync failed; using local cart.',
          category: LogCategory.network, error: e);
      return Success(localItems);
    }
  }

  static List<CartItem>? _itemsOf(Result<List<CartItem>> result) =>
      switch (result) {
        Success(:final value) => value,
        Failure() => null,
      };

  static List<CartSyncLine> _linesOf(List<CartItem> items) => [
        for (final item in items)
          CartSyncLine(
            productId: item.product.id,
            color: item.color,
            length: item.length,
            quantity: item.quantity,
            sample: item.sample,
          ),
      ];

  /// Union merge: local order first, the server value wins per line.
  static List<CartSyncLine> _merge(
    List<CartItem> localItems,
    List<CartSyncLine> remoteLines,
  ) {
    final byKey = <String, CartSyncLine>{
      for (final line in _linesOf(localItems)) line.key: line,
    };
    for (final line in remoteLines) {
      byKey[line.key] = line;
    }
    return byKey.values.toList();
  }

  static CartItem _toItem(CartSyncLine line, Product product) => CartItem(
        product: product,
        color: line.color,
        length: line.length,
        quantity: line.quantity,
        sample: line.sample,
      );
}
