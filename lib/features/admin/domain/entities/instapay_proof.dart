import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';

/// Display length of the short order handle shown in review rows.
const instapayShortOrderIdLength = 8;

/// First [instapayShortOrderIdLength] characters of [id], unchanged when the
/// id is already short (deep links and fixtures carry ids of both shapes).
String shortInstapayOrderId(String id) =>
    id.length <= instapayShortOrderIdLength
        ? id
        : id.substring(0, instapayShortOrderIdLength);

/// One pending InstaPay transfer proof awaiting admin review.
///
/// Mirrors one row of `public.admin_list_instapay_proofs()` (migration 082):
/// the proof itself plus the order total and customer name the admin needs
/// to decide, joined server-side because `payments` is owner-only under RLS.
final class InstapayProof extends Equatable {
  const InstapayProof({
    required this.proofId,
    required this.paymentId,
    required this.orderId,
    required this.total,
    required this.customerName,
    required this.storagePath,
    required this.createdAt,
    this.reference,
  });

  /// `instapay_proofs.id` — the value the review function acts on.
  final String proofId;

  /// `payments.id` behind the proof (returned by the review call).
  final String paymentId;

  /// `orders.id` the payment belongs to.
  final String orderId;

  /// Order total in integer minor units, exactly as the order recorded it.
  final Money total;

  /// Payer name; never empty (falls back to the short order id).
  final String customerName;

  /// Admin-entered transfer reference, when the customer supplied one.
  final String? reference;

  /// Path inside the private `instapay-proofs` bucket; empty when the
  /// customer submitted the proof without a stored file.
  final String storagePath;

  /// When the proof was submitted (server timestamp).
  final DateTime createdAt;

  /// Short order handle for the row header and the name fallback.
  String get shortOrderId => shortInstapayOrderId(orderId);

  /// Whether a proof file exists to preview.
  bool get hasProofFile => storagePath.isNotEmpty;

  @override
  List<Object?> get props => [
        proofId,
        paymentId,
        orderId,
        total,
        customerName,
        reference,
        storagePath,
        createdAt,
      ];
}

/// Result of the admin OCR assist for one proof.
///
/// Parsed from the `ocr-instapay-proof` edge function. It is a hint only:
/// the admin still approves or rejects manually.
final class InstapayOcrResult extends Equatable {
  const InstapayOcrResult({
    required this.amountsMinor,
    required this.references,
    required this.matchesTotal,
    this.totalMinor,
  });

  final List<int> amountsMinor;
  final List<String> references;
  final bool matchesTotal;
  final int? totalMinor;

  static InstapayOcrResult? fromResponse(Object? data) {
    if (data is! Map) return null;
    final amounts = data['amounts_minor'];
    final matches = data['matches_total'];
    if (amounts is! List || matches is! bool) return null;
    final references = data['references'];
    final total = data['total_minor'];
    return InstapayOcrResult(
      amountsMinor: amounts.whereType<int>().toList(),
      references: references is List
          ? references.whereType<String>().toList()
          : const [],
      matchesTotal: matches,
      totalMinor: total is int ? total : null,
    );
  }

  @override
  List<Object?> get props =>
      [amountsMinor, references, matchesTotal, totalMinor];
}
