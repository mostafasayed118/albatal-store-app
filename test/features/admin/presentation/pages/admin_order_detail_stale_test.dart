import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_order_detail_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/test_only_admin_repository.dart';

class _SeededCubit extends AdminCubit {
  _SeededCubit(super.orders, {required super.access, required super.customers});

  void seed(AdminState state) => emit(state);
}

void main() {
  testWidgets('a stale selected order is never rendered for another order id',
      (tester) async {
    final repo = TestOnlyAdminRepository()
      ..orderDetailsResult = const Success(null);
    final cubit = _SeededCubit(repo, access: repo, customers: repo)
      ..seed(AdminState(
        status: AdminStatus.ready,
        selectedOrder: AdminOrder(
          id: 'a',
          status: AdminOrderStatus.paid,
          total: const Money.egp(100),
          placedAt: DateTime(2026),
          customerName: 'Stale Customer',
        ),
      ));
    addTearDown(cubit.close);

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BlocProvider<AdminCubit>.value(
        value: cubit,
        child: const AdminOrderDetailPage(orderId: 'b'),
      ),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('Stale Customer'), findsNothing);
    expect(find.text('Order not found'), findsOneWidget);
  });
}
