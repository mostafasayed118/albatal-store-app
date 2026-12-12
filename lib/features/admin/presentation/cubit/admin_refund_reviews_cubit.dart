import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/paymob_refund_review.dart';
import '../../domain/repositories/admin_refund_reviews_port.dart';

enum AdminRefundReviewsStatus { initial, loading, ready, error }

/// One completed review attempt, consumed by the page's snackbar listener.
///
/// [seq] makes two identical outcomes distinct states: Bloc drops an
/// emit whose state equals the previous one, which would silently
/// swallow the second confirmation.
final class AdminRefundReviewAction extends Equatable {
  const AdminRefundReviewAction({
    required this.reviewId,
    required this.approve,
    required this.seq,
    this.failed = false,
  });

  final String reviewId;
  final bool approve;
  final int seq;
  final bool failed;

  @override
  List<Object?> get props => [reviewId, approve, seq, failed];
}

final class AdminRefundReviewsState extends Equatable {
  const AdminRefundReviewsState({
    this.status = AdminRefundReviewsStatus.initial,
    this.reviews = const [],
    this.reviewingIds = const {},
    this.errorCode,
    this.errorMessage,
    this.lastAction,
  });

  final AdminRefundReviewsStatus status;
  final List<PaymobRefundReview> reviews;

  /// Reviews with a write in flight — drives the per-row spinner and
  /// disables the row's buttons.
  final Set<String> reviewingIds;

  final String? errorCode;
  final String? errorMessage;
  final AdminRefundReviewAction? lastAction;

  /// Whether a review for [reviewId] is currently in flight.
  bool isReviewing(String reviewId) => reviewingIds.contains(reviewId);

  AdminRefundReviewsState copyWith({
    AdminRefundReviewsStatus? status,
    List<PaymobRefundReview>? reviews,
    Set<String>? reviewingIds,
    String? errorCode,
    String? errorMessage,
    AdminRefundReviewAction? lastAction,
    bool clearError = false,
  }) =>
      AdminRefundReviewsState(
        status: status ?? this.status,
        reviews: reviews ?? this.reviews,
        reviewingIds: reviewingIds ?? this.reviewingIds,
        errorCode: clearError ? null : (errorCode ?? this.errorCode),
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        lastAction: lastAction ?? this.lastAction,
      );

  @override
  List<Object?> get props => [
        status,
        reviews,
        reviewingIds,
        errorCode,
        errorMessage,
        lastAction,
      ];
}

/// Manual refund moderation for captured-after-expiry payments.
///
/// Loads the server-side pending queue and reviews one capture at a
/// time per row. Approval is decisive server-side (order refund
/// recorded + queue row closed atomically), so on success the row
/// leaves the queue; on failure it stays — the row is retryable and
/// the page shows the coded error. Rejection REQUIRES a note (the UI
/// disables confirm until one is typed; the server enforces it too)
/// and never touches the order's refund flag.
class AdminRefundReviewsCubit extends Cubit<AdminRefundReviewsState> {
  AdminRefundReviewsCubit({required AdminRefundReviewsPort repository})
      : _repository = repository,
        super(const AdminRefundReviewsState());

  final AdminRefundReviewsPort _repository;

  /// Review ids with a write in flight: re-entry for the same row is
  /// dropped, so a double tap cannot send two reviews.
  final Set<String> _reviewing = {};

  /// Monotonic load token: a slow earlier read must not overwrite a
  /// newer queue (pull-to-refresh while the first load resolves).
  int _loadGeneration = 0;

  int _actionSeq = 0;

  Future<void> load() async {
    final generation = ++_loadGeneration;
    if (isClosed) return;
    emit(state.copyWith(
        status: AdminRefundReviewsStatus.loading, clearError: true));
    final result = await _repository.listPendingReviews();
    if (isClosed || generation != _loadGeneration) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminRefundReviewsStatus.ready,
          reviews: value,
          clearError: true,
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminRefundReviewsStatus.error,
          errorCode: error.code,
          errorMessage: error.message,
        ));
    }
  }

  /// Records the refund for [reviewId] (optional [note]).
  Future<void> approve(String reviewId, {String? note}) =>
      _review(reviewId, approve: true, note: note);

  /// Dismisses [reviewId] WITHOUT resolving the order refund. A blank
  /// [note] is refused locally (coded failure, no server call) — the
  /// same rule the RPC enforces.
  Future<void> reject(String reviewId, {required String note}) {
    if (note.trim().isEmpty) {
      if (isClosed) return Future.value();
      emit(state.copyWith(
        errorCode: kAdminRefundReviewsReviewFailed,
        errorMessage: 'Failed to review the refund',
        lastAction: AdminRefundReviewAction(
          reviewId: reviewId,
          approve: false,
          seq: ++_actionSeq,
          failed: true,
        ),
      ));
      return Future.value();
    }
    return _review(reviewId, approve: false, note: note);
  }

  Future<void> _review(
    String reviewId, {
    required bool approve,
    String? note,
  }) async {
    if (isClosed || !_reviewing.add(reviewId)) return;
    emit(state.copyWith(reviewingIds: {..._reviewing}));
    final result = await _repository.reviewRefundReview(reviewId,
        approve: approve, note: note);
    _reviewing.remove(reviewId);
    if (isClosed) return;
    switch (result) {
      case Success():
        emit(state.copyWith(
          status: AdminRefundReviewsStatus.ready,
          reviews: state.reviews.where((r) => r.id != reviewId).toList(),
          reviewingIds: {..._reviewing},
          clearError: true,
          lastAction: AdminRefundReviewAction(
            reviewId: reviewId,
            approve: approve,
            seq: ++_actionSeq,
          ),
        ));
      case Failure(:final error):
        emit(state.copyWith(
          // The row stays (and stays actionable): a failed write must
          // be retryable, and the queue itself is still loaded.
          reviewingIds: {..._reviewing},
          errorCode: error.code,
          errorMessage: error.message,
          lastAction: AdminRefundReviewAction(
            reviewId: reviewId,
            approve: approve,
            seq: ++_actionSeq,
            failed: true,
          ),
        ));
    }
  }
}
