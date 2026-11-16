import 'package:al_batal_elite/features/storefront/presentation/pages/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('locale and RTL: Arabic then back to English', (tester) async {
    // Step 1 — start in English LTR.
    await pumpRealApp(tester);
    final englishContext = tester.element(find.byType(HomePage));
    expect(Directionality.of(englishContext), TextDirection.ltr);

    // Step 2 — Settings lives on the authenticated profile; sign in first.
    await signInThroughUi(tester);
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arabic').first);
    await tester.pumpAndSettle();

    // Step 3 — pop back to the shell and open Home (the RTL screen to
    // assert). Settings pops to Profile, not Home, so navigate explicitly.
    await backToShell(tester);
    await tapNav(tester, 'الرئيسية');
    final arabicContext = tester.element(find.byType(HomePage));
    expect(Directionality.of(arabicContext), TextDirection.rtl);

    // Step 4 — settings is a top-level route, so pop back to the shell
    // before using the now-Arabic labels.
    await backToShell(tester);
    await tapNav(tester, 'الحساب');
    await tester.tap(find.text('الإعدادات').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإنجليزية').first);
    await tester.pumpAndSettle();
    await backToShell(tester);
    await tapNav(tester, 'Home');

    expect(Directionality.of(tester.element(find.byType(HomePage))),
        TextDirection.ltr);
  });
}
