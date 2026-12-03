import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/repositories/admin_reviews_port.dart';

enum AdminReviewsStatus { initial, loading, ready, error }

/// One pending-review row (id, product, text, rating, saved reply).
typedef PendingReview = PendingReviewRow;

final class AdminReviewsState extends Equatable {
  const AdminReviewsState({
    this.status = AdminReviewsStatus.initial,
    this.pending = const [],
    this.errorMessage,
    this.errorCode,
  });

  final AdminReviewsStatus status;
  final List<PendingReview> pending;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  AdminReviewsState copyWith({
    AdminReviewsStatus? status,
    List<PendingReview>? pending,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminReviewsState(
        status: status ?? this.status,
        pending: pending ?? this.pending,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [status, pending, errorMessage, errorCode];
}

/// Review moderation for the admin hub (feature-batch §9). The page no
/// longer drives the repository directly (audit 2026-09-13) — it
/// renders this cubit, exactly like the coupons surface.
class AdminReviewsCubit extends Cubit<AdminReviewsState> {
  AdminReviewsCubit({required AdminReviewsPort repository})
      : _repository = repository,
        super(const AdminReviewsState());

  final AdminReviewsPort _repository;

  /// Review ids with a moderation write in flight. Re-entry for the same row
  /// is dropped: a double tap used to send duplicate approve/reject writes,
  /// and a late failure could error the queue after the row was removed.
  final Set<String> _pendingModerations = {};

  /// Review ids with a reply write in flight (same re-entry rule as
  /// moderation: a double tap sends one RPC).
  final Set<String> _pendingReplies = {};

  Future<void> load() async {
    emit(state.copyWith(status: AdminReviewsStatus.loading));
    final result = await _repository.fetchPendingReviews();
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(status: AdminReviewsStatus.ready, pending: value));
      case Failure(:final error):
        emit(state.copyWith(
            status: AdminReviewsStatus.error,
            errorMessage: error.message,
            errorCode: error.code));
    }
  }

  /// Approve/reject a row; on success it leaves the pending queue.
  Future<void> moderate(String id, {required bool approve}) async {
    if (!_pendingModerations.add(id)) return;
    try {
      final result = await _repository.setReviewStatus(
          id, approve ? 'approved' : 'rejected');
      if (isClosed) return;
      switch (result) {
        case Success():
          emit(state.copyWith(
              pending: state.pending.where((r) => r.id != id).toList()));
        case Failure(:final error):
          emit(state.copyWith(
            status: AdminReviewsStatus.error,
            errorMessage: error.message,
            errorCode: error.code,
          ));
      }
    } finally {
      _pendingModerations.remove(id);
    }
  }

  /// Saves the shop's reply to [id]. An empty [text] clears it.
  ///
  /// The server owns trim/timestamp on the write; the local row is updated
  /// with the same normalization so the queue reflects the save without a
  /// refetch.
  Future<void> reply(String id, String text) async {
    if (!_pendingReplies.add(id)) return;
    try {
      final result = await _repository.replyToReview(id, text);
      if (isClosed) return;
      switch (result) {
        case Success():
          final trimmed = text.trim();
          final replyText = trimmed.isEmpty ? null : trimmed;
          final repliedAt = replyText == null ? null : DateTime.now();
          emit(state.copyWith(
            status: AdminReviewsStatus.ready,
            pending: state.pending
                .map((r) => r.id == id
                    ? (
                        id: r.id,
                        product: r.product,
                        text: r.text,
                        rating: r.rating,
                        adminReply: replyText,
                        repliedAt: repliedAt,
                      )
                    : r)
                .toList(),
          ));
        case Failure(:final error):
          emit(state.copyWith(
            status: AdminReviewsStatus.error,
            errorMessage: error.message,
            errorCode: error.code,
          ));
      }
    } finally {
      _pendingReplies.remove(id);
    }
  }
}
