import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/paymob_refund_review.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_refund_reviews_port.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_refund_reviews_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPort extends Mock implements AdminRefundReviewsPort {}

PaymobRefundReview _review(String id) => PaymobRefundReview(
      id: id,
      paymobTxnId: 'txn-$id',
      paymobOrderId: 'po-$id',
      paymentId: 'pay-$id',
      orderId: '11111111-2222-3333-4444-555555555555',
      amount: const Money(25900),
      currency: 'EGP',
      reason: PaymobRefundReason.paidAfterExpiry,
      createdAt: DateTime.utc(2026, 12, 12, 10, 30),
    );

void main() {
  late _MockPort port;
  late AdminRefundReviewsCubit cubit;

  setUp(() {
    port = _MockPort();
    cubit = AdminRefundReviewsCubit(repository: port);
  });

  tearDown(() async {
    await cubit.close();
  });

  Future<void> loadWith(List<PaymobRefundReview> reviews) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success(reviews));
    await cubit.load();
  }

  test('load success lands ready with the queue', () async {
    await loadWith([_review('r1')]);

    expect(cubit.state.status, AdminRefundReviewsStatus.ready);
    expect(cubit.state.reviews.map((r) => r.id), ['r1']);
  });

  test('load denial lands in error state with the access-denied code',
      () async {
    when(() => port.listPendingReviews()).thenAnswer((_) async => const Failure(
        AppError('denied', code: kAdminRefundReviewsAccessDenied)));

    await cubit.load();

    expect(cubit.state.status, AdminRefundReviewsStatus.error);
    expect(cubit.state.errorCode, kAdminRefundReviewsAccessDenied);
  });

  test('approve success removes the row and records the action', () async {
    await loadWith([_review('r1'), _review('r2')]);
    when(() => port.reviewRefundReview('r1',
        approve: true,
        note: any(named: 'note'))).thenAnswer((_) async => const Success(null));

    await cubit.approve('r1');

    expect(cubit.state.reviews.map((r) => r.id), ['r2']);
    expect(cubit.state.lastAction?.approve, isTrue);
    expect(cubit.state.lastAction?.failed, isFalse);
    verify(() => port.reviewRefundReview('r1',
        approve: true, note: any(named: 'note'))).called(1);
  });

  test('approve failure keeps the row actionable with the coded error',
      () async {
    await loadWith([_review('r1')]);
    when(() =>
        port.reviewRefundReview('r1',
            approve: true, note: any(named: 'note'))).thenAnswer((_) async =>
        const Failure(AppError('boom', code: kAdminRefundReviewsReviewFailed)));

    await cubit.approve('r1');

    expect(cubit.state.reviews.map((r) => r.id), ['r1']);
    expect(cubit.state.errorCode, kAdminRefundReviewsReviewFailed);
    expect(cubit.state.lastAction?.failed, isTrue);
    expect(cubit.state.isReviewing('r1'), isFalse);
  });

  test('reject without a note never reaches the port', () async {
    await loadWith([_review('r1')]);

    await cubit.reject('r1', note: '   ');

    verifyNever(() => port.reviewRefundReview(any(),
        approve: any(named: 'approve'), note: any(named: 'note')));
    expect(cubit.state.reviews.map((r) => r.id), ['r1']);
    expect(cubit.state.lastAction?.failed, isTrue);
    expect(cubit.state.errorCode, kAdminRefundReviewsReviewFailed);
  });

  test('review action equality distinguishes seq and outcome', () {
    const a = AdminRefundReviewAction(reviewId: 'r1', approve: true, seq: 1);
    const same = AdminRefundReviewAction(reviewId: 'r1', approve: true, seq: 1);
    const later =
        AdminRefundReviewAction(reviewId: 'r1', approve: true, seq: 2);
    const failed = AdminRefundReviewAction(
        reviewId: 'r1', approve: true, seq: 1, failed: true);
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    expect(a, isNot(later));
    expect(a, isNot(failed));
  });

  test('reject with a note forwards it and removes the row', () async {
    await loadWith([_review('r1')]);
    when(() => port.reviewRefundReview('r1',
        approve: false,
        note: 'already repaid')).thenAnswer((_) async => const Success(null));

    await cubit.reject('r1', note: 'already repaid');

    expect(cubit.state.reviews, isEmpty);
    verify(() => port.reviewRefundReview('r1',
        approve: false, note: 'already repaid')).called(1);
  });
}
