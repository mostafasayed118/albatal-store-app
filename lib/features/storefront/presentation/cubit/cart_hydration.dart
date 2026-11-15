import 'dart:async';

/// Hydrates the persisted cart only after the catalog load has settled.
///
/// Why: [CartRepository.readCart] resolves product ids through the catalog's
/// id index. On a cold start that index is empty until [CatalogCubit.load]
/// completes, so an early restore falls back to one network fetch per line
/// (and drops every line when offline). Waiting for the load makes the
/// persistent catalog cache the warm path and keeps the badge correct
/// without a burst of id lookups.
///
/// A failed or timed-out load still runs the restore because the repository
/// may have restored its persistent offline cache.
Future<void> restoreCartAfterCatalog({
  required Future<void> catalogLoad,
  required Future<void> Function() restoreCart,
  Duration timeout = const Duration(seconds: 15),
}) async {
  try {
    await catalogLoad.timeout(timeout);
  } on TimeoutException {
    // The catalog load is slow; restore from whatever cache exists rather
    // than leaving the cart empty for the whole session.
  } catch (_) {
    // A failed catalog load is not the cart's problem: the repository
    // already degraded to its persistent cache. Restore whatever it has.
  }
  await restoreCart();
}
