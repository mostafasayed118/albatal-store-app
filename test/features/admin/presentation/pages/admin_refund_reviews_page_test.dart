import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/paymob_refund_review.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_refund_reviews_port.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_refund_reviews_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_refund_reviews_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/feedback_view.dart';
import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:al_batal_elite/shared/utils/app_date_formats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

Widget _harness(AdminRefundReviewsCubit cubit, AdminRefundReviewsPort port) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AdminRefundReviewsPage(cubit: cubit, repository: port),
    );

// The page's BlocProvider owns the injected cubit and closes it when
// the tree is disposed — tests must NOT addTearDown(cubit.close)
// (same verified deadlock as the InstaPay page tests).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  late _MockPort port;

  setUp(() {
    port = _MockPort();
  });

  testWidgets('loading shows the loading feedback, not the empty state',
      (tester) async {
    final gate = Completer<Result<List<PaymobRefundReview>>>();
    when(() => port.listPendingReviews()).thenAnswer((_) => gate.future);
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await tester.pump();

    expect(find.byType(FeedbackView), findsOneWidget);
    expect(find.text('No pending refund reviews'), findsNothing);

    gate.complete(const Success([]));
    await _settle(tester);
  });

  testWidgets('empty queue shows the empty state', (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => const Success(<PaymobRefundReview>[]));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('No pending refund reviews'), findsOneWidget);
  });

  testWidgets('non-admin denial surfaces as the access-denied error',
      (tester) async {
    when(() => port.listPendingReviews()).thenAnswer((_) async => const Failure(
        AppError('Failed to load refund reviews',
            code: kAdminRefundReviewsAccessDenied)));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('Access denied: admin only'), findsOneWidget);
  });

  testWidgets('pending row shows order, amount, reason, txn, date, actions',
      (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('Order #11111111'), findsOneWidget);
    expect(find.text('259 EGP'), findsOneWidget);
    expect(find.textContaining('Paid after expiry'), findsOneWidget);
    expect(find.textContaining('txn-r1'), findsOneWidget);
    expect(
      find.textContaining(AppDateFormats.dayMonthYearTime('en')
          .format(DateTime.utc(2026, 12, 12, 10, 30))),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'View order'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Confirm refund'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Reject'), findsOneWidget);
  });

  testWidgets('approve flow confirms and removes the row', (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    when(() => port.reviewRefundReview('r1',
        approve: true,
        note: any(named: 'note'))).thenAnswer((_) async => const Success(null));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund'));
    await _settle(tester);
    expect(
        find.textContaining('records the order as refunded'), findsOneWidget);

    // Card button + dialog confirm share the label; the dialog is last.
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund').last);
    await _settle(tester);

    verify(() => port.reviewRefundReview('r1',
        approve: true, note: any(named: 'note'))).called(1);
    expect(find.textContaining('txn-r1'), findsNothing);
    expect(find.text('Refund recorded'), findsOneWidget);
  });

  testWidgets('reject requires a note before confirm enables', (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    when(() => port.reviewRefundReview('r1',
        approve: false,
        note: any(named: 'note'))).thenAnswer((_) async => const Success(null));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
    await _settle(tester);

    final confirm = find.widgetWithText(FilledButton, 'Reject');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'already repaid');
    await _settle(tester);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

    await tester.tap(confirm);
    await _settle(tester);

    verify(() => port.reviewRefundReview('r1',
        approve: false, note: 'already repaid')).called(1);
    expect(find.textContaining('txn-r1'), findsNothing);
  });

  testWidgets('cancelling the approve dialog never calls the port',
      (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await _settle(tester);

    verifyNever(() => port.reviewRefundReview(any(),
        approve: any(named: 'approve'), note: any(named: 'note')));
    expect(find.textContaining('txn-r1'), findsOneWidget);
  });

  testWidgets('a denied approval surfaces the access-denied snackbar',
      (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    when(() => port.reviewRefundReview('r1',
            approve: true, note: any(named: 'note')))
        .thenAnswer((_) async => const Failure(
            AppError('denied', code: kAdminRefundReviewsAccessDenied)));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund').last);
    await _settle(tester);

    expect(find.text('Access denied: admin only'), findsOneWidget);
    expect(find.textContaining('txn-r1'), findsOneWidget);
  });

  testWidgets('the row shows a spinner while its review is in flight',
      (tester) async {
    final gate = Completer<Result<void>>();
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    when(() => port.reviewRefundReview('r1',
        approve: true,
        note: any(named: 'note'))).thenAnswer((_) => gate.future);
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund').last);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsWidgets);

    gate.complete(const Success(null));
    await _settle(tester);
  });

  testWidgets('load-failed code shows its title and retry recovers',
      (tester) async {
    var loads = 0;
    when(() => port.listPendingReviews()).thenAnswer((_) async {
      loads++;
      return loads == 1
          ? const Failure(AppError('down', code: kAdminRefundReviewsLoadFailed))
          : const Success(<PaymobRefundReview>[]);
    });
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('Could not load refund reviews'), findsWidgets);

    await tester.tap(find.text('Retry'));
    await _settle(tester);

    expect(find.text('No pending refund reviews'), findsOneWidget);
  });

  testWidgets('uncoded load failure passes server prose through verbatim',
      (tester) async {
    when(() => port.listPendingReviews()).thenAnswer((_) async =>
        const Failure(AppError('queue exploded upstream', code: 'x1')));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('queue exploded upstream'), findsOneWidget);
  });

  testWidgets('non-EGP amount and currency-mismatch reason render',
      (tester) async {
    final review = PaymobRefundReview(
      id: 'r9',
      paymobTxnId: 'txn-r9',
      amount: const Money(100),
      currency: 'USD',
      reason: PaymobRefundReason.currencyMismatch,
      createdAt: DateTime.utc(2026, 12, 12, 10, 30),
    );
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([review]));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    expect(find.text('1 EGP USD'), findsOneWidget);
    expect(find.textContaining('Currency mismatch'), findsOneWidget);
    expect(find.text('Order deleted'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'View order'), findsNothing);
  });

  testWidgets('view order pushes the admin order detail route', (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    final cubit = AdminRefundReviewsCubit(repository: port);
    final router = GoRouter(
      initialLocation: Routes.adminRefundReviews,
      routes: [
        GoRoute(
          path: Routes.adminRefundReviews,
          builder: (_, __) =>
              AdminRefundReviewsPage(cubit: cubit, repository: port),
        ),
        GoRoute(
          path: Routes.adminOrderDetail,
          builder: (_, state) => Scaffold(
            body: Text('ORDER ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));
    await _settle(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'View order'));
    await _settle(tester);

    expect(find.text('ORDER 11111111-2222-3333-4444-555555555555'),
        findsOneWidget);
  });

  testWidgets('a generic approval failure shows the review-failed copy',
      (tester) async {
    when(() => port.listPendingReviews())
        .thenAnswer((_) async => Success([_review('r1')]));
    when(() => port.reviewRefundReview('r1',
            approve: true, note: any(named: 'note')))
        .thenAnswer((_) async => const Failure(
            AppError('write failed', code: kAdminRefundReviewsReviewFailed)));
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm refund').last);
    await _settle(tester);

    expect(find.text('Could not save the review. Please try again.'),
        findsOneWidget);
    expect(find.textContaining('txn-r1'), findsOneWidget);
  });

  testWidgets('pull-to-refresh reloads the queue', (tester) async {
    var loads = 0;
    when(() => port.listPendingReviews()).thenAnswer((_) async {
      loads++;
      return Success([_review('r1')]);
    });
    final cubit = AdminRefundReviewsCubit(repository: port);

    await tester.pumpWidget(_harness(cubit, port));
    await _settle(tester);
    expect(loads, 1);

    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _settle(tester);

    expect(loads, greaterThan(1));
    expect(find.textContaining('txn-r1'), findsOneWidget);
  });
}
