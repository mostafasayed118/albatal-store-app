import 'package:al_batal_elite/features/storefront/presentation/pages/details_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/home_page.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('browse and search: home to a product via catalog',
      (tester) async {
    // Step 1 — launch lands on home with the real app shell.
    await pumpRealApp(tester);
    expect(find.byType(HomePage), findsOneWidget);

    // Step 2 — navigate to Categories through the real NavigationBar.
    await tapNav(tester, 'Categories');

    // Step 3 — open the Silk category, which routes into the catalog.
    await tester.tap(find.text('Silk').first);
    await tester.pumpAndSettle();

    // Step 4 — scroll the lazy catalog and ensure the page still responds.
    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -400));
    await tester.pumpAndSettle();

    // Step 5 — type a search query through the real search bar.
    final field = find.descendant(
      of: find.byType(StitchSearchBar),
      matching: find.byType(TextField),
    );
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Silk');
    await tester.pumpAndSettle();

    // Step 6 — open a product from the results.
    await tester.tap(find.text('Royal Emerald Silk').first);
    await tester.pumpAndSettle();

    expect(find.byType(DetailsPage), findsOneWidget);
  });
}
