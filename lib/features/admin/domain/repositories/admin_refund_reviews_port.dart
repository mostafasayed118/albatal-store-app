import '../../../../core/error/result.dart';
import '../entities/paymob_refund_review.dart';

// ─── Paymob refund review failures ──────────────────────────────────────────
// Feature-owned codes, same protocol as the InstaPay port: the admin
// surface localizes this queue itself, and the cubit carries these
// through state so the page never matches English prose. Wire-stable:
// tests compare them.

/// The pending refund queue did not load.
const kAdminRefundReviewsLoadFailed = 'admin_refund_reviews_load_failed';

/// A review write failed for a reason the app cannot classify further
/// (also used when a rejection arrives without its required note).
const kAdminRefundReviewsReviewFailed = 'admin_refund_reviews_review_failed';

/// The caller is not an admin (`assert_admin` 42501 / `not_admin`).
const kAdminRefundReviewsAccessDenied = 'admin_refund_reviews_access_denied';

/// The review row no longer exists (`review_not_found`).
const kAdminRefundReviewsNotFound = 'admin_refund_reviews_not_found';

/// The review was already decided (`review_already_reviewed`).
const kAdminRefundReviewsAlreadyReviewed =
    'admin_refund_reviews_already_reviewed';

/// Narrow port for the Paymob refund-review queue (migration 098).
///
/// Reads and writes are server-authoritative RPCs
/// (`list_paymob_refund_reviews` / `review_paymob_refund_review`):
/// approval records the order refund and closes the queue row in one
/// transaction, so queue state and order refund state cannot disagree.
abstract interface class AdminRefundReviewsPort {
  /// Pending reviews, newest first (server-side filter).
  Future<Result<List<PaymobRefundReview>>> listPendingReviews();

  /// Approves/rejects [reviewId]. Approval records the refund through
  /// the order path server-side; rejection requires a [note] and
  /// leaves the order's refund flag untouched.
  Future<Result<void>> reviewRefundReview(
    String reviewId, {
    required bool approve,
    String? note,
  });
}
