import '../../../../core/error/result.dart';

/// One row of the pending-review moderation queue.
///
/// [adminReply] is the shop's saved reply (null when none was written);
/// [repliedAt] is the server timestamp of that reply.
typedef PendingReviewRow = ({
  String id,
  String product,
  String text,
  int rating,
  String? adminReply,
  DateTime? repliedAt,
});

/// Narrow port for review moderation (ISP).
///
/// Split out of [AdminRepository] (audit). [AdminReviewsCubit] depends on
/// this instead of the ~20-method facade.
abstract interface class AdminReviewsPort {
  /// Pending review rows with their saved shop reply, when present.
  Future<Result<List<PendingReviewRow>>> fetchPendingReviews();

  /// Sets a review's moderation status (`approved` / `rejected`).
  Future<Result<void>> setReviewStatus(String id, String status);

  /// Writes the shop's reply to a review.
  ///
  /// Trimmed server-side; an empty [reply] clears the reply and its
  /// timestamp.
  Future<Result<void>> replyToReview(String id, String reply);
}
