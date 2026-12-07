/// Server half of the back-in-stock alert (migration 094).
///
/// Thin port over `restock_subscriptions` so the alert-store decorator
/// stays unit-testable: tests inject a recording fake instead of mocking
/// the Supabase client. Throws on transport/auth failure — the decorator
/// decides the fallback (keep the local toggle), never this port.
abstract interface class RestockSubscriptionRemote {
  /// Returns the product ids the signed-in customer is subscribed to.
  Future<Set<String>> readSubscriptions();

  /// Idempotently registers [productIds] for the signed-in customer.
  Future<void> subscribe(Set<String> productIds);

  /// Removes [productIds] for the signed-in customer.
  Future<void> unsubscribe(Set<String> productIds);
}

/// Capability for a back-in-stock store that can push its local watched
/// ids to the server. Kept OFF the base store contract on purpose (the
/// same pattern as `ClearableAddressRepository`): existing fakes stay
/// valid and consumers type-test with `is`.
abstract interface class RestockSyncable {
  /// Best-effort push of the local watched ids. No-op when signed out;
  /// never throws (a sync failure keeps the local toggle).
  Future<void> syncFromLocal();
}
