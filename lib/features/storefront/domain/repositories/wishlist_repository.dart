import '../../../../core/error/result.dart';

/// Abstraction for wishlist persistence.
///
/// Lives in the domain layer so the presentation Cubit never imports
/// from data. The data layer provides the concrete implementation.
/// Returns [Result] so callers receive errors at this boundary.
abstract interface class WishlistRepository {
  Future<Result<Set<String>>> readWishlist();
  Future<Result<void>> writeWishlist(Set<String> ids);
}

/// Capability for repositories that can propagate removals to the server.
///
/// Kept separate from [WishlistRepository] so local/legacy implementations
/// keep compiling unchanged. A repository without it only updates the local
/// list (guest semantics); the Supabase decorator implements it so a
/// removed product cannot be resurrected by the union-merge RPC.
abstract interface class WishlistRemovalRepository {
  Future<Result<void>> writeWishlistWithRemovals(
    Set<String> ids,
    Set<String> removed,
  );
}
