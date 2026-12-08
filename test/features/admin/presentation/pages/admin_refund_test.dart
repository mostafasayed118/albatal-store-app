import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_order_detail_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

AdminOrder _order(AdminOrderStatus status, {bool refundNeeded = false}) =>
    AdminOrder(
      id: 'o-1',
      status: status,
      total: const Money.egp(100),
      placedAt: DateTime(2026),
      customerName: 'Ahmed',
      refundNeeded: refundNeeded,
      itemCount: 1,
    );

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  late _MockAdminRepository repo;
  late AdminCubit cubit;

  setUp(() {
    repo = _MockAdminRepository();
    cubit = AdminCubit(repo, access: repo, customers: repo);
    addTearDown(cubit.close);
    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success([_order(AdminOrderStatus.paid)]));
  });

  test('markRefunded forwards the note and reloads the detail', () async {
    var detail = _order(AdminOrderStatus.paid);
    when(() => repo.getOrderDetails('o-1'))
        .thenAnswer((_) async => Success(detail));
    when(() => repo.markOrderRefunded('o-1', note: any(named: 'note')))
        .thenAnswer((_) async {
      detail = _order(AdminOrderStatus.refunded);
      return const Success(null);
    });

    await cubit.loadOrderDetails('o-1');
    await cubit.markRefunded('o-1', note: 'bank transfer');

    verify(() => repo.markOrderRefunded('o-1', note: 'bank transfer'))
        .called(1);
    expect(cubit.state.selectedOrder?.status, AdminOrderStatus.refunded);
    expect(cubit.state.selectedOrder?.refundNeeded, isFalse);
  });

  test('a rejected refund surfaces the coded failure', () async {
    when(() => repo.getOrderDetails('o-1'))
        .thenAnswer((_) async => Success(_order(AdminOrderStatus.shipped)));
    when(() => repo.markOrderRefunded('o-1', note: any(named: 'note')))
        .thenAnswer((_) async => const Failure(
              AppError('cannot refund', code: kAdminRefundFailed),
            ));

    await cubit.loadOrderDetails('o-1');
    await cubit.markRefunded('o-1');

    expect(cubit.state.status, AdminStatus.error);
    expect(cubit.state.errorCode, kAdminRefundFailed);
  });

  group('detail surface', () {
    Widget harness() => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<AdminCubit>.value(
            value: cubit,
            child: const AdminOrderDetailPage(orderId: 'o-1'),
          ),
        );

    testWidgets('refund action shows for a paid order and records the note',
        (tester) async {
      _tall(tester);
      var detail = _order(AdminOrderStatus.paid);
      when(() => repo.getOrderDetails('o-1'))
          .thenAnswer((_) async => Success(detail));
      when(() => repo.markOrderRefunded('o-1', note: any(named: 'note')))
          .thenAnswer((_) async {
        detail = _order(AdminOrderStatus.refunded);
        return const Success(null);
      });

      await tester.pumpWidget(harness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mark refunded'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byKey(const ValueKey('adminRefundNote')), 'bank transfer');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      verify(() => repo.markOrderRefunded('o-1', note: 'bank transfer'))
          .called(1);
      expect(find.text('Refund recorded'), findsOneWidget);
    });

    testWidgets('no refund action on a plain cancellation', (tester) async {
      _tall(tester);
      when(() => repo.getOrderDetails('o-1'))
          .thenAnswer((_) async => Success(_order(AdminOrderStatus.cancelled)));

      await tester.pumpWidget(harness());
      await tester.pumpAndSettle();

      expect(find.text('Mark refunded'), findsNothing);
    });

    testWidgets('a cancelled order that owes money can be refunded',
        (tester) async {
      _tall(tester);
      when(() => repo.getOrderDetails('o-1')).thenAnswer((_) async =>
          Success(_order(AdminOrderStatus.cancelled, refundNeeded: true)));

      await tester.pumpWidget(harness());
      await tester.pumpAndSettle();

      expect(find.text('Mark refunded'), findsOneWidget);
    });
  });
}
