/// Public API of the addresses feature for other features.
///
/// The audit's cross-feature rule (2026-09-21, P2): features never reach
/// into another feature's internals — they import this barrel. Exports
/// are limited to what is actually consumed across features today.
///
/// P2-30: presentation types (`AddressesCubit`, `AddressForm`) are NOT
/// exported here — cross-feature presentation consumers import those
/// files directly (deep imports), keeping this barrel domain-only.
library;

export 'domain/repositories/address_repository.dart';
