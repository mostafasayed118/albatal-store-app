/// Public API of the auth feature for other features.
///
/// The audit's cross-feature rule (2026-09-21, P2): features never reach
/// into another feature's internals — they import this barrel. Exports
/// are limited to what is actually consumed across features today.
///
/// P2-30: presentation types (`AuthCubit`) are NOT exported here — a
/// barrel that re-exports cubits couples every importer to the whole
/// presentation layer. Cross-feature presentation consumers import the
/// cubit file directly (deep import), keeping this barrel domain-only.
library;

export 'domain/repositories/order_snapshot_port.dart';
