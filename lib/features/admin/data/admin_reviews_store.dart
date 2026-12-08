import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../../../core/utils/safe_parse.dart';
import '../domain/repositories/admin_reviews_port.dart';

/// Review moderation reads/writes for [SupabaseAdminRepository].
///
/// Implements [AdminReviewsPort] against Supabase; the facade keeps the
/// `AdminRepository` surface and delegates here unchanged.
final class SupabaseAdminReviews implements AdminReviewsPort {
  SupabaseAdminReviews({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  /// Bounded pending-review queue page.
  static const _pendingReviewsLimit = 100;

  @override
  Future<Result<List<PendingReviewRow>>> fetchPendingReviews() =>
      Result.guard(() async {
        final rows = await _client
            .from('product_reviews')
            .select('id, product_id, text, rating, admin_reply, replied_at')
            .eq('status', 'pending')
            .order('created_at', ascending: false)
            .limit(_pendingReviewsLimit);
        // Total decode parity with the customers fetch: mistyped rows
        // degrade to skips instead of one malformed review failing the
        // whole pending queue. Rows without a usable id/product_id
        // cannot be moderated or navigated to, so they are skipped.
        // (`rows` is statically List via the typed Postgrest builder.)
        final list = rows
            .whereType<Map<String, dynamic>>()
            .where((row) => row['id'] is String && row['product_id'] is String)
            .map((row) {
              final id = optString(row, 'id') ?? '';
              final product = optString(row, 'product_id') ?? '';
              final reply = optString(row, 'admin_reply');
              return (
                id: id,
                product: product,
                text: safeString(row, 'text'),
                rating: safeInt(row, 'rating'),
                adminReply: reply == null || reply.isEmpty ? null : reply,
                repliedAt: safeDateTime(row, 'replied_at'),
              );
            })
            .where((r) => r.id.isNotEmpty && r.product.isNotEmpty)
            .toList();
        return list;
      }, 'Failed to fetch pending reviews', code: kAdminReviewsLoadFailed);

  @override
  Future<Result<void>> setReviewStatus(String id, String status) =>
      Result.guard<void>(() async {
        await _client
            .from('product_reviews')
            .update({'status': status}).eq('id', id);
      }, 'Failed to update review status', code: kAdminReviewUpdateFailed);

  @override
  Future<Result<void>> replyToReview(String id, String reply) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_reply_to_review', params: {
          'p_review_id': id,
          // Postgres btrim() strips spaces only, so tabs/newlines sent raw
          // would survive and publish an empty "Shop reply" block.
          'p_reply': reply.trim(),
        });
      }, 'Failed to save the review reply', code: kAdminReviewUpdateFailed);
}
