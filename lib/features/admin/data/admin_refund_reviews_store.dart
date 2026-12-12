import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/error/app_error.dart';
import '../../../../core/error/result.dart';
import '../../../../core/utils/safe_parse.dart';
import '../../../../shared/services/logger.dart';
import '../domain/entities/paymob_refund_review.dart';
import '../domain/repositories/admin_refund_reviews_port.dart';
import 'admin_mappers.dart';

/// Paymob refund-review queue for the admin hub (migration 098).
///
/// Reads go through `list_paymob_refund_reviews('pending')` and writes
/// through `review_paymob_refund_review` — both SECURITY DEFINER with
/// `assert_admin()` server-side, because the queue table itself is
/// fully revoked under RLS. Approval records the order refund and
/// closes the queue row in that same server transaction; the client
/// only records the admin's decision + note.
final class SupabaseAdminRefundReviews implements AdminRefundReviewsPort {
  SupabaseAdminRefundReviews({required SupabaseClient client})
      : _client = client;

  final SupabaseClient _client;

  @override
  Future<Result<List<PaymobRefundReview>>> listPendingReviews() async {
    try {
      final response = await _client.rpc(
        'list_paymob_refund_reviews',
        params: {'p_status': 'pending'},
      );
      final rows = response is List ? response : const <dynamic>[];
      // Mistyped rows degrade to skips (same fail-soft contract as the
      // InstaPay queue): one malformed row must not blank the surface.
      final reviews = <PaymobRefundReview>[];
      for (final row in rows) {
        final review = AdminMappers.paymobRefundReviewFromRow(safeMap(row));
        if (review != null) reviews.add(review);
      }
      return Success(reviews);
    } on PostgrestException catch (e, st) {
      Log.e('Refund review load failed', error: e, stackTrace: st);
      return Failure(AppError(
        'Failed to load refund reviews',
        cause: e,
        stackTrace: st,
        code: _failureCode(e, loading: true),
      ));
    } catch (e, st) {
      return Failure(AppError(
        'Failed to load refund reviews',
        cause: e,
        stackTrace: st,
        code: kAdminRefundReviewsLoadFailed,
      ));
    }
  }

  @override
  Future<Result<void>> reviewRefundReview(
    String reviewId, {
    required bool approve,
    String? note,
  }) async {
    final trimmedNote = note?.trim();
    try {
      final response = await _client.rpc(
        'review_paymob_refund_review',
        params: {
          'p_id': reviewId,
          'p_status': approve ? 'approved' : 'rejected',
          'p_note':
              trimmedNote == null || trimmedNote.isEmpty ? null : trimmedNote,
        },
      );
      // The RPC contract is `{ok: true, code: 'approved'|'rejected'}`.
      // Anything else is a failed review — the row must stay in the
      // queue (and stay actionable) rather than silently vanish.
      final data = safeMap(response);
      if (data['ok'] == true) return const Success(null);
      return const Failure(AppError(
        'Failed to review the refund',
        code: kAdminRefundReviewsReviewFailed,
      ));
    } on PostgrestException catch (e, st) {
      Log.e('Refund review write failed', error: e, stackTrace: st);
      return Failure(AppError(
        'Failed to review the refund',
        cause: e,
        stackTrace: st,
        code: _failureCode(e, loading: false),
      ));
    } catch (e, st) {
      return Failure(AppError(
        'Failed to review the refund',
        cause: e,
        stackTrace: st,
        code: kAdminRefundReviewsReviewFailed,
      ));
    }
  }

  /// Maps a Postgrest rejection to the feature's stable failure code.
  ///
  /// `assert_admin()` raises 42501 `not_admin`; the review RPC raises
  /// `review_not_found` (P0002), `review_already_reviewed` and
  /// `reject_note_required`/`invalid_note` (22023). Everything else
  /// collapses to the generic load/review failure for its direction.
  String _failureCode(PostgrestException e, {required bool loading}) {
    final code = (e.code ?? '').toUpperCase();
    final message = e.message.toLowerCase();
    if (code == '42501' || message.contains('not_admin')) {
      return kAdminRefundReviewsAccessDenied;
    }
    if (!loading) {
      if (code == 'P0002' || message.contains('review_not_found')) {
        return kAdminRefundReviewsNotFound;
      }
      if (message.contains('review_already_reviewed')) {
        return kAdminRefundReviewsAlreadyReviewed;
      }
      return kAdminRefundReviewsReviewFailed;
    }
    return kAdminRefundReviewsLoadFailed;
  }
}
