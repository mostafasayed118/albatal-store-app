import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/app_image.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_flash_sale_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _product = Product(
  id: 'silk-01',
  name: 'Royal Emerald Silk',
  category: 'Silk',
  price: Money.egp(1290),
  imageColor: 0xFF176B57,
  imageAsset: 'https://cdn.example.com/fabric.jpg',
  imageAlts: {'https://cdn.example.com/fabric.jpg': 'Close-up of the hem'},
);

Widget _host(Product product) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: StitchFlashSaleCard(product: product)),
    );

void main() {
  testWidgets('the flash-sale image uses the CMS alt text', (tester) async {
    await tester.pumpWidget(_host(_product));

    final image = tester.widget<AppImage>(find.byType(AppImage));
    expect(image.semanticsLabel, 'Close-up of the hem');
  });

  testWidgets('without alt text the product name stays the image label',
      (tester) async {
    await tester.pumpWidget(_host(const Product(
      id: 'silk-02',
      name: 'Royal Emerald Silk',
      category: 'Silk',
      price: Money.egp(1290),
      imageColor: 0xFF176B57,
      imageAsset: 'https://cdn.example.com/fabric.jpg',
    )));

    final image = tester.widget<AppImage>(find.byType(AppImage));
    expect(image.semanticsLabel, 'Royal Emerald Silk');
  });
}
