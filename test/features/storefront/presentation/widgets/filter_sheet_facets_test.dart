import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_state.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/filter_sheet.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _product = Product(
  id: 'p1',
  name: 'Page Silk',
  category: 'Silk',
  price: Money.egp(500),
  imageColor: 0xFF176B57,
  colors: ['Gold'],
);

Widget _harness(CatalogState state) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: FilterSheet(
          state: state,
          onApply: ({
            required category,
            required color,
            required priceMin,
            required priceMax,
            required weight,
            required width,
            required fabricKeyword,
            required inStockOnly,
            required sellByLengthOnly,
            required minRating,
            required remnantsOnly,
          }) {},
        ),
      ),
    );

void main() {
  testWidgets('the price slider bounds come from server facets',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(CatalogState(
      status: CatalogStatus.ready,
      allProducts: const [_product],
      facets: const CatalogFacets(
        minPrice: Money.egp(100),
        maxPrice: Money.egp(900),
        colors: ['Emerald'],
        categoryCounts: {'Silk': 1},
        total: 1,
      ),
    )));

    // The page alone would collapse to 500..500 (a fixed price). The facet
    // range must drive both bounds instead.
    expect(find.textContaining('100'), findsWidgets);
    expect(find.textContaining('900'), findsWidgets);
    expect(find.textContaining('500 EGP'), findsNothing);
  });
}
