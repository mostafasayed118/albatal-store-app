import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_category_chips.dart';
import 'package:al_batal_elite/shared/l10n/catalog_category_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final en = AppLocalizationsEn();
  final ar = AppLocalizationsAr();

  group('catalogCategoryLabel (P2-12/P2-61)', () {
    test('known fabric families localize in Arabic', () {
      expect(catalogCategoryLabel(ar, 'Silk'), 'حرير');
      expect(catalogCategoryLabel(ar, 'Cotton'), 'قطن');
      expect(catalogCategoryLabel(ar, 'Velvet'), 'مخمل');
      expect(catalogCategoryLabel(ar, 'Linen'), 'كتان');
      expect(catalogCategoryLabel(ar, 'Wool'), 'صوف');
    });

    test('English stays the stored spelling', () {
      expect(catalogCategoryLabel(en, 'Silk'), 'Silk');
      expect(catalogCategoryLabel(en, 'gold'), 'gold'); // passthrough
      expect(catalogCategoryLabel(en, 'silk'), 'Silk'); // case-insensitive
      expect(catalogCategoryLabel(en, ' Silk '), 'Silk'); // trims
    });

    test('the All sentinel localizes too', () {
      expect(catalogCategoryLabel(ar, 'All'), 'الكل');
      expect(catalogCategoryLabel(en, 'All'), 'All');
    });

    test('unknown DB values pass through untranslated', () {
      expect(catalogCategoryLabel(ar, 'Cashmere'), 'Cashmere');
      expect(catalogCategoryLabel(en, 'Cashmere'), 'Cashmere');
    });
  });

  testWidgets('Arabic chips show localized labels but emit raw values',
      (tester) async {
    String? tapped;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StitchCategoryChips(
            selected: 'All',
            categories: const ['Silk', 'Cotton'],
            onSelect: (value) => tapped = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('حرير'), findsOneWidget);
    expect(find.text('قطن'), findsOneWidget);
    expect(find.text('Silk'), findsNothing);

    await tester.tap(find.text('حرير'));
    expect(tapped, 'Silk');
  });
}
