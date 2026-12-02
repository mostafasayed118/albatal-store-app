import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_products_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/widgets/catalog/admin_product_filter_bar.dart';
import 'package:al_batal_elite/features/admin/presentation/widgets/orders/admin_order_filter_bar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

Widget _app(Widget child, Widget Function(Widget) wrap) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: wrap(child)),
    );

void main() {
  testWidgets('order filter bar mirrors a query set on the cubit later',
      (tester) async {
    final cubit = AdminCubit(_MockAdminRepository());
    Widget wrap(Widget child) =>
        BlocProvider<AdminCubit>.value(value: cubit, child: child);

    await tester.pumpWidget(_app(
      const AdminOrderFilterBar(
        state: AdminState(status: AdminStatus.ready),
      ),
      wrap,
    ));
    expect(find.text('laila'), findsNothing);

    // The cubit clears/changes the query while the bar stays mounted (e.g.
    // a programmatic reset); the field must follow the applied filter.
    await tester.pumpWidget(_app(
      const AdminOrderFilterBar(
        state: AdminState(status: AdminStatus.ready, orderSearch: 'laila'),
      ),
      wrap,
    ));
    await tester.pump();

    expect(find.text('laila'), findsOneWidget);
  });

  testWidgets('product filter bar mirrors a query set on the cubit later',
      (tester) async {
    final cubit = AdminProductsCubit(repository: _MockAdminRepository());
    Widget wrap(Widget child) =>
        BlocProvider<AdminProductsCubit>.value(value: cubit, child: child);

    await tester.pumpWidget(_app(
      const AdminProductFilterBar(
        state: AdminProductsState(status: AdminProductsStatus.ready),
      ),
      wrap,
    ));
    expect(find.text('velvet'), findsNothing);

    await tester.pumpWidget(_app(
      const AdminProductFilterBar(
        state: AdminProductsState(
          status: AdminProductsStatus.ready,
          search: 'velvet',
        ),
      ),
      wrap,
    ));
    await tester.pump();

    expect(find.text('velvet'), findsOneWidget);
  });
}
