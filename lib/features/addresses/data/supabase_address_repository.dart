import '../../../../core/error/app_error.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/services/logger.dart';
import '../../storefront/storefront.dart';
import '../domain/entities/address.dart';
import '../domain/repositories/address_repository.dart';
import '../domain/repositories/address_sync_remote.dart';

/// [AddressRepository] with cloud sync (migration 095).
///
/// Decorator over the local repository: guests (no session) behave
/// byte-identically to [local] — the sync path only engages when
/// [session] reports a signed-in user.
///
/// - `read`: reads locally, then pulls the server book. A non-empty
///   server book is union-merged (server wins per id), re-pushed and
///   persisted locally and returned. An empty server book is seeded from
///   the local one. Remote failure logs and falls back to local.
/// - `save`: writes locally first, then pushes best-effort. A remote
///   failure surfaces as [kFailureSave] (sync pending); the local book
///   is intact.
/// - `clearAddresses`: LOCAL ONLY. It runs on sign-out / account switch
///   (AuthCubit); deleting the server book there would erase the next
///   sign-in's addresses.
final class SupabaseAddressRepository implements ClearableAddressRepository {
  SupabaseAddressRepository({
    required ClearableAddressRepository local,
    required AddressSyncRemote remote,
    required AuthSessionPort session,
  })  : _local = local,
        _remote = remote,
        _session = session;

  final ClearableAddressRepository _local;
  final AddressSyncRemote _remote;
  final AuthSessionPort _session;

  bool get _signedIn => _session.currentUserEmail() != null;

  @override
  Future<Result<List<Address>>> read() async {
    final local = await _local.read();
    if (!_signedIn) return local;
    final localBook = _bookOf(local);
    if (localBook == null) return local;
    try {
      final remoteBook = await _remote.pullAddresses();
      if (remoteBook.isEmpty) {
        await _remote.pushAddresses(localBook);
        return local;
      }
      final merged = _merge(localBook, remoteBook);
      await _remote.pushAddresses(merged);
      final persisted = await _local.save(merged);
      return switch (persisted) {
        Success() => Success(merged),
        Failure(:final error) => Failure(error),
      };
    } on Exception catch (e) {
      Log.w('address sync failed; using local book.',
          category: LogCategory.network, error: e);
      return local;
    }
  }

  @override
  Future<Result<void>> save(List<Address> addresses) async {
    final local = await _local.save(addresses);
    if (local is Failure) return local;
    if (!_signedIn) return local;
    try {
      await _remote.pushAddresses(addresses);
      return local;
    } on Exception catch (e, st) {
      Log.w('address push failed; will retry on next read.',
          category: LogCategory.network, error: e);
      return Failure(AppError(
        'Addresses saved on this device; sync pending.',
        cause: e,
        stackTrace: st,
        code: kFailureSave,
      ));
    }
  }

  @override
  Future<Result<void>> clearAddresses() => _local.clearAddresses();

  static List<Address>? _bookOf(Result<List<Address>> result) =>
      switch (result) {
        Success(:final value) => value,
        Failure() => null,
      };

  /// Union merge by id: local order first, the server value wins.
  static List<Address> _merge(List<Address> local, List<Address> remote) {
    final byId = <String, Address>{for (final a in local) a.id: a};
    for (final a in remote) {
      byId[a.id] = a;
    }
    return byId.values.toList();
  }
}
