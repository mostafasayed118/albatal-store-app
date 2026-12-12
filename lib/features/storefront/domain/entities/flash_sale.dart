import 'package:equatable/equatable.dart';

/// An active flash sale as read from the `flash_sales` table.
///
/// The repository maps raw RPC rows into this entity so the cubit and
/// pages switch on typed values instead of raw string keys; unknown or
/// malformed row shapes degrade to defaults (or are skipped) instead of
/// throwing at map time.
final class FlashSale extends Equatable {
  const FlashSale({
    required this.productId,
    this.discountPct = FlashSale.defaultDiscountPct,
    this.endsAt,
    this.id = '',
  });

  /// Fallback discount shown when a row carries no usable value — the
  /// same placeholder the storefront has always rendered.
  static const int defaultDiscountPct = 15;

  final String productId;
  final int discountPct;
  final DateTime? endsAt;

  /// Server row id (`flash_sales.id`), used only as the deterministic
  /// tie-breaker when two sales share percent + end time (Wave 1: server
  /// and client must pick the same row). Empty for hand-built values.
  final String id;

  @override
  List<Object?> get props => [productId, discountPct, endsAt, id];
}
