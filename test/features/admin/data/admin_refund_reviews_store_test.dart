import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/data/admin_refund_reviews_store.dart';
import 'package:al_batal_elite/features/admin/domain/entities/paymob_refund_review.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_refund_reviews_port.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockClient extends Mock implements SupabaseClient {}

/// Awaitable RPC chain: the store awaits `client.rpc(...)` directly.
class _FakeRpcBuilder extends Fake implements PostgrestFilterBuilder<Object?> {
  _FakeRpcBuilder.value(this._payload) : _error = null;
  _FakeRpcBuilder.error(this._error) : _payload = null;

  final Object? _payload;
  final Object? _error;

  @override
  Future<R> then<R>(FutureOr<R> Function(Object? value) onValue,
      {Function? onError}) {
    final error = _error;
    final future = error != null
        ? Future<Object?>.error(error)
        : Future<Object?>.value(_payload);
    return future.then(onValue, onError: onError);
  }
}

T _value<T>(Result<T> result) => switch (result) {
      Success<T>(:final value) => value,
      Failure<T>() => fail('expected Success, got ${result.error.message}'),
    };

String _errorCode<T>(Result<T> result) => switch (result) {
      Success<T>() => fail('expected Failure'),
      Failure<T>(:final error) => error.code!,
    };

Map<String, dynamic> _row({Map<String, dynamic> overrides = const {}}) => {
      'id': 'r1',
      'paymob_txn_id': 'txn-9001',
      'paymob_order_id': 'po-77',
      'payment_id': 'pay-1',
      'order_id': '11111111-2222-3333-4444-555555555555',
      'user_id': 'u1',
      'amount_cents': 25900,
      'currency': 'EGP',
      'reason': 'paid_after_expiry',
      'status': 'pending',
      'created_at': '2026-12-12T10:30:00Z',
      ...overrides,
    };

void main() {
  late _MockClient client;
  late SupabaseAdminRefundReviews store;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    client = _MockClient();
    store = SupabaseAdminRefundReviews(client: client);
  });

  void stubList(Object? payload) {
    when(() => client.rpc<dynamic>('list_paymob_refund_reviews',
            params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpcBuilder.value(payload));
  }

  void stubListError(PostgrestException error) {
    when(() => client.rpc<dynamic>('list_paymob_refund_reviews',
            params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpcBuilder.error(error));
  }

  void stubReview(Object? payload) {
    when(() => client.rpc<dynamic>('review_paymob_refund_review',
            params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpcBuilder.value(payload));
  }

  void stubReviewError(PostgrestException error) {
    when(() => client.rpc<dynamic>('review_paymob_refund_review',
            params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpcBuilder.error(error));
  }

  Map<String, dynamic> capturedParams(String fn) {
    final captured = verify(
            () => client.rpc<dynamic>(fn, params: captureAny(named: 'params')))
        .captured;
    return (captured.single as Map).cast<String, dynamic>();
  }

  group('listPendingReviews', () {
    test('calls list_paymob_refund_reviews(pending) and maps rows', () async {
      stubList([
        _row(),
        _row(overrides: {
          'id': 'r2',
          'order_id': null,
          'payment_id': null,
          'reason': 'amount_mismatch',
          'amount_cents': 100,
        }),
        // Malformed rows are skipped, not fatal to the queue.
        _row(overrides: {'id': 'bad', 'amount_cents': -5}),
        _row(overrides: {'id': '', 'reason': 'paid_after_expiry'}),
      ]);

      final reviews = _value(await store.listPendingReviews());

      expect(capturedParams('list_paymob_refund_reviews'),
          {'p_status': 'pending'});
      expect(reviews, hasLength(2));
      expect(reviews.first.id, 'r1');
      expect(reviews.first.orderId, '11111111-2222-3333-4444-555555555555');
      expect(reviews.first.paymentId, 'pay-1');
      expect(reviews.first.amount.minorUnits, 25900);
      expect(reviews.first.reason, 'paid_after_expiry');
      // Deleted order/payment rows stay reviewable with null links.
      expect(reviews.last.orderId, isNull);
      expect(reviews.last.paymentId, isNull);
    });

    test('maps the admin gate (42501 not_admin) to access denied', () async {
      stubListError(
          const PostgrestException(message: 'not_admin', code: '42501'));

      final result = await store.listPendingReviews();

      expect(_errorCode(result), kAdminRefundReviewsAccessDenied);
    });

    test('maps other failures to the load code', () async {
      stubListError(
          const PostgrestException(message: 'connection reset', code: '08006'));

      final result = await store.listPendingReviews();

      expect(_errorCode(result), kAdminRefundReviewsLoadFailed);
    });
  });

  group('reviewRefundReview', () {
    test('approve sends p_id/p_status approved/p_note and accepts ok',
        () async {
      stubReview({'ok': true, 'code': 'approved', 'id': 'r1'});

      final result =
          await store.reviewRefundReview('r1', approve: true, note: ' sent ');

      expect(result, isA<Success<void>>());
      expect(capturedParams('review_paymob_refund_review'), {
        'p_id': 'r1',
        'p_status': 'approved',
        'p_note': 'sent',
      });
    });

    test('reject sends p_status rejected with the note', () async {
      stubReview({'ok': true, 'code': 'rejected', 'id': 'r1'});

      final result = await store.reviewRefundReview('r1',
          approve: false, note: 'customer was already repaid');

      expect(result, isA<Success<void>>());
      expect(capturedParams('review_paymob_refund_review'), {
        'p_id': 'r1',
        'p_status': 'rejected',
        'p_note': 'customer was already repaid',
      });
    });

    test('a non-ok payload is a failed review, never a silent success',
        () async {
      stubReview({'ok': false, 'code': 'whatever'});

      final result = await store.reviewRefundReview('r1', approve: true);

      expect(_errorCode(result), kAdminRefundReviewsReviewFailed);
    });

    test('maps denial, not-found and already-reviewed', () async {
      stubReviewError(
          const PostgrestException(message: 'not_admin', code: '42501'));
      expect(
        _errorCode(await store.reviewRefundReview('r1', approve: true)),
        kAdminRefundReviewsAccessDenied,
      );

      stubReviewError(
          const PostgrestException(message: 'review_not_found', code: 'P0002'));
      expect(
        _errorCode(await store.reviewRefundReview('r1', approve: true)),
        kAdminRefundReviewsNotFound,
      );

      stubReviewError(const PostgrestException(
          message: 'review_already_reviewed', code: '22023'));
      expect(
        _errorCode(await store.reviewRefundReview('r1', approve: true)),
        kAdminRefundReviewsAlreadyReviewed,
      );
    });

    test('a non-Postgrest throw collapses to the generic review code',
        () async {
      when(() => client.rpc<dynamic>('review_paymob_refund_review',
              params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpcBuilder.error(StateError('boom')));

      final result = await store.reviewRefundReview('r1', approve: true);

      expect(_errorCode(result), kAdminRefundReviewsReviewFailed);
    });
  });

  group('transport failures', () {
    test('a non-Postgrest throw on load collapses to the load code', () async {
      when(() => client.rpc<dynamic>('list_paymob_refund_reviews',
              params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpcBuilder.error(StateError('boom')));

      final result = await store.listPendingReviews();

      expect(_errorCode(result), kAdminRefundReviewsLoadFailed);
    });
  });

  group('PaymobRefundReview entity', () {
    PaymobRefundReview review({String reason = 'paid_after_expiry'}) =>
        PaymobRefundReview(
          id: 'r1',
          paymobTxnId: 'txn-9001',
          paymobOrderId: 'po-77',
          paymentId: 'pay-1',
          orderId: '11111111-2222-3333-4444-555555555555',
          amount: const Money(25900),
          currency: 'EGP',
          reason: reason,
          createdAt: DateTime.utc(2026, 12, 12, 10, 30),
        );

    test('value equality covers every field', () {
      expect(review(), review());
      expect(review().hashCode, review().hashCode);
      expect(review(reason: 'amount_mismatch'), isNot(review()));
      expect(review().shortOrderId, '11111111');
    });
  });
}
