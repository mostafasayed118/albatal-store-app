import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/low_stock_variant.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_low_stock_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_inventory_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  const variants = [
    LowStockVariant(
      variantId: 'v1',
      productName: 'Emerald Silk',
      size: '140cm',
      color: 'Green',
      stock: 4,
    ),
    LowStockVariant(
      variantId: 'v2',
      productName: 'Navy Velvet',
      size: '120cm',
      color: 'Navy',
      stock: 8,
    ),
  ];

  Future<void> pumpPage(WidgetTester tester) async {
    when(() => repo.getLowStockProducts(threshold: any(named: 'threshold')))
        .thenAnswer((_) async => const Success(variants));
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BlocProvider<AdminLowStockCubit>(
        create: (_) => AdminLowStockCubit(sales: repo, catalog: repo),
        child: const AdminInventoryPage(),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('summary counts the loaded alert rows and their metres',
      (tester) async {
    await pumpPage(tester);

    expect(find.text('Variants: 2 • Stock: 12'), findsOneWidget);
  });

  testWidgets('search narrows the alert list and the summary', (tester) async {
    await pumpPage(tester);
    expect(find.text('Emerald Silk'), findsOneWidget);
    expect(find.text('Navy Velvet'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('adminInventorySearch')), 'navy');
    await tester.pumpAndSettle();

    expect(find.text('Navy Velvet'), findsOneWidget);
    expect(find.text('Emerald Silk'), findsNothing);
    expect(find.text('Variants: 1 • Stock: 8'), findsOneWidget);
  });

  testWidgets('a search with no match shows No results found', (tester) async {
    await pumpPage(tester);

    await tester.enterText(
        find.byKey(const ValueKey('adminInventorySearch')), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No results found'), findsOneWidget);
    expect(find.text('Variants: 0 • Stock: 0'), findsOneWidget);
  });
}
