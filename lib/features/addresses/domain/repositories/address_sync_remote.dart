import '../entities/address.dart';

/// Server half of the address-book sync (migration 095).
///
/// Thin port over the `addresses` table so the repository decorator
/// stays unit-testable: tests inject a recording fake instead of mocking
/// the Supabase client. Throws on transport/auth failure; the decorator
/// decides the fallback (local book), never this port.
abstract interface class AddressSyncRemote {
  /// Pulls the signed-in customer's saved addresses.
  Future<List<Address>> pullAddresses();

  /// Replaces the signed-in customer's server address book with
  /// [addresses] (upsert + delete of rows no longer present).
  Future<void> pushAddresses(List<Address> addresses);
}
