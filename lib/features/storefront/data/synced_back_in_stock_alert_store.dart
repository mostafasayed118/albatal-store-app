import 'dart:async';

import '../../../../shared/services/logger.dart';
import '../../../../shared/services/notification_service.dart';
import '../domain/repositories/auth_session_port.dart';
import '../domain/repositories/restock_subscription_remote.dart';

/// [BackInStockAlertStore] with server persistence (migration 094).
///
/// Decorator over the local store: guests (no session) behave
/// byte-identically to [local] — the remote path only engages when
/// [session] reports a signed-in user.
///
/// - `watchedProductIds`: returns the local set; when signed in it also
///   pushes that set to the server (best effort) so a customer who
///   toggled while signed out still gets notified.
/// - `setWatched`: writes locally first (offline source of truth), then
///   pushes the single toggle. A remote failure logs and keeps the local
///   toggle — never surfaces as an error to the UI.
final class SyncedBackInStockAlertStore
    implements BackInStockAlertStore, RestockSyncable {
  SyncedBackInStockAlertStore({
    required BackInStockAlertStore local,
    required RestockSubscriptionRemote remote,
    required AuthSessionPort session,
  })  : _local = local,
        _remote = remote,
        _session = session;

  final BackInStockAlertStore _local;
  final RestockSubscriptionRemote _remote;
  final AuthSessionPort _session;

  bool get _signedIn => _session.currentUserEmail() != null;

  @override
  Set<String> get watchedProductIds {
    final ids = _local.watchedProductIds;
    if (_signedIn) unawaited(syncFromLocal());
    return ids;
  }

  @override
  bool isWatched(String productId) => _local.isWatched(productId);

  @override
  void setWatched(String productId, bool enabled) {
    _local.setWatched(productId, enabled);
    if (!_signedIn) return;
    unawaited(_push(productId, enabled));
  }

  @override
  Future<void> syncFromLocal() async {
    if (!_signedIn) return;
    final ids = _local.watchedProductIds;
    if (ids.isEmpty) return;
    try {
      await _remote.subscribe(ids);
    } on Exception catch (e) {
      Log.w('restock subscription sync failed; local alerts kept.',
          category: LogCategory.network, error: e);
    }
  }

  Future<void> _push(String productId, bool enabled) async {
    try {
      if (enabled) {
        await _remote.subscribe({productId});
      } else {
        await _remote.unsubscribe({productId});
      }
    } on Exception catch (e) {
      Log.w('restock toggle sync failed; local alert kept.',
          category: LogCategory.network, error: e);
    }
  }
}
