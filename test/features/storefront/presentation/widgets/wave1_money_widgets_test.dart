import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/metered_price_line.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/name_and_price.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/price_text.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCatalogRepository extends Mock implements CatalogRepository {}

Widget _plain(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  testWidgets(
      'NameAndPrice follows the 1m override for metered products '
      '(AUD-001)', (tester) async {
    await tester.pumpWidget(_plain(const NameAndPrice(
      product: Product(
        id: 'meter-01',
        name: 'Metered Silk',
        category: 'Silk',
        price: Money(10000),
        imageColor: 0xFF064E3B,
        sellByLength: true,
        variantPrices: {'Emerald-1m': Money(11000)},
      ),
      selectedColor: 'Emerald',
      selectedLength: '12.5',
    )));

    expect(
      find.byWidgetPredicate(
          (w) => w is PriceText && w.amount == const Money(11000)),
      findsOneWidget,
    );
  });

  testWidgets('flashPctForProduct resolves the live catalog sale (AUD-002)',
      (tester) async {
    final repo = _MockCatalogRepository();
    when(() => repo.fetchProducts())
        .thenAnswer((_) async => const Success(<Product>[]));
    when(() => repo.fetchCategories())
        .thenAnswer((_) async => const Success(<String>[]));
    when(() => repo.getActiveFlashSales())
        .thenAnswer((_) async => const Success([
              FlashSale(productId: 'p1', discountPct: 20),
            ]));

    final catalog = CatalogCubit(repo);
    try {
      await catalog.load();

      BuildContext? capturedContext;
      await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
          value: catalog,
          child: Builder(builder: (context) {
            capturedContext = context;
            return const SizedBox.shrink();
          }),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));

      expect(flashPctForProduct(capturedContext!, 'p1'), 20);
      expect(flashPctForProduct(capturedContext!, 'missing'), 0);
    } finally {
      // CatalogCubit owns the 60s flash poll timer (plus ticker, debounce,
      // and countdown stream), all cancelled/closed by close(). Unmount
      // the tree first, then close explicitly here so no periodic timer
      // is pending when testWidgets finishes — addTearDown alone runs
      // after that check on CI Flutter 3.47.5.
      await tester.pumpWidget(const SizedBox.shrink());
      await catalog.close();
    }
  });
}
