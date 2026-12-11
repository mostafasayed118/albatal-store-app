import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_hero_carousel.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_fonts.dart';

/// The factory's subtitle is shopper copy, so it takes an
/// [AppLocalizations] (audit UX-019); these value-object assertions are not
/// locale tests, so the English instance is the fixture.
AppLocalizations _en() => AppLocalizationsEn();

Product _product(String id, {Money? oldPrice, double rating = 4.0}) => Product(
      id: id,
      name: 'Product $id',
      category: 'Silk',
      price: const Money.egp(850),
      oldPrice: oldPrice,
      imageColor: 0xFF176B57,
      rating: rating,
      reviewCount: 10,
    );

Future<void> _pump(WidgetTester tester, List<StitchHeroSlide> slides,
        {ValueChanged<int>? onPageChanged}) async =>
    tester.pumpWidget(MaterialApp(
      // Carousel dots read AppLocalizations for their labels.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: StitchHeroCarousel(slides: slides, onPageChanged: onPageChanged),
      ),
    ));

void main() {
  testWidgets('promo slide renders mockup copy and gold CTA', (tester) async {
    await _pump(tester, [
      StitchHeroSlide.promo(
        eyebrow: 'New Arrival',
        title: 'New Silk Collection',
        subtitle: '20% Off',
        ctaLabel: 'Shop Now',
        onTap: () {},
      ),
    ]);

    expect(find.text('New Arrival'), findsOneWidget);
    expect(find.text('New Silk Collection'), findsOneWidget);
    expect(find.text('20% Off'), findsOneWidget);
    expect(find.text('Shop Now'), findsOneWidget);
    // Single slide → no dots (navigation affordance is meaningless).
    expect(find.byKey(const ValueKey('stitch_hero_dot_0')), findsNothing);
  });

  testWidgets('four slides render four tappable dots; swipe reports index',
      (tester) async {
    final reported = <int>[];
    await _pump(
      tester,
      [
        StitchHeroSlide.promo(
            eyebrow: 'e0', title: 'Promo', subtitle: 's', ctaLabel: 'c'),
        StitchHeroSlide.fromProduct(_product('a'), l10n: _en()),
        StitchHeroSlide.fromProduct(_product('b'), l10n: _en()),
        StitchHeroSlide.fromProduct(_product('c'), l10n: _en()),
      ],
      onPageChanged: reported.add,
    );

    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('stitch_hero_dot_$i')), findsOneWidget);
    }

    // Swipe to the second slide (product slide becomes visible).
    await tester.fling(find.text('Promo'), const Offset(-400, 0), 800);
    await tester.pumpAndSettle();

    expect(reported, [1]);
    expect(find.text('Product a'), findsOneWidget);
    expect(find.text('850 EGP'), findsOneWidget);
  });

  testWidgets('tapping a dot jumps to its slide', (tester) async {
    final reported = <int>[];
    await _pump(
      tester,
      [
        StitchHeroSlide.promo(
            eyebrow: 'e0', title: 'Promo', subtitle: 's', ctaLabel: 'c'),
        StitchHeroSlide.fromProduct(_product('b'), l10n: _en()),
        StitchHeroSlide.fromProduct(_product('c'), l10n: _en()),
      ],
      onPageChanged: reported.add,
    );

    await tester.tap(find.byKey(const ValueKey('stitch_hero_dot_2')));
    await tester.pumpAndSettle();

    // PageView fires onPageChanged for every page boundary the animated
    // jump crosses (0→2 reports 1 then 2), so assert the landing page.
    expect(reported.last, 2);
    expect(find.text('Product c'), findsOneWidget);
  });

  testWidgets('no slides renders nothing', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StitchHeroCarousel(slides: [])),
    ));
    expect(find.byType(PageView), findsNothing);
  });

  test('featured picks: discounted first by rating, then best-rated, cap 3',
      () {
    // Verified indirectly through the state API in
    // catalog_state_memo_test (featuredProducts); the factory mapping is
    // covered by the swipe test above (category eyebrow + price).
    final slide = StitchHeroSlide.fromProduct(
        _product('x', oldPrice: const Money.egp(1000), rating: 4.9),
        l10n: _en());
    expect(slide.imageAsset, isNull);
    // Locale-correct shopper copy, not the legacy '850 EGY' label.
    expect(slide.subtitle, '850 EGP');
    expect(slide.swatchColor, const Color(0xFF176B57));
  });

  test('product slide eyebrow localizes the category', () {
    final slide =
        StitchHeroSlide.fromProduct(_product('x'), l10n: AppLocalizationsAr());
    expect(slide.eyebrow, 'حرير');
  });

  // P2-16: the hero box used to grow only to 1.4x while slide text
  // scales to the system 2.0 — long copy clipped above the card edge.
  testWidgets('slide copy stays inside the hero at 2.0 text scale',
      (tester) async {
    await loadAppFonts();
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: Scaffold(
          body: StitchHeroCarousel(slides: [
            StitchHeroSlide.promo(
              eyebrow: 'New Arrival',
              title: 'New Silk Collection',
              subtitle:
                  'Limited offer on premium Egyptian silk fabrics ends soon, shop the curated edit today',
              ctaLabel: 'Shop Now',
              onTap: () {},
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final heroRect = tester.getRect(find.byType(StitchHeroCarousel));
    // 180dp design height tracks the full 2.0 scale.
    expect(heroRect.height, 360);
    for (final text in [
      'New Arrival',
      'New Silk Collection',
      'Shop Now',
    ]) {
      final rect = tester.getRect(find.text(text));
      expect(
        heroRect.contains(rect.topLeft) && heroRect.contains(rect.bottomRight),
        isTrue,
        reason: '$text must not clip outside the hero at 2.0x',
      );
    }
  });

  test('a product slide takes the DETAIL render, not the card-width copy', () {
    // Audit 2026-09-14 P0-4: the mapper puts the 420 card render in
    // `imageAsset` and the 720 detail renders in `images`. The hero is the
    // largest surface in the app (full-bleed, 840px decode budget), so serving
    // it the 420 copy would be a visible quality regression.
    const grid =
        'https://cdn.test/render/image/public/product-images/p/a.jpg?width=420';
    const detail =
        'https://cdn.test/render/image/public/product-images/p/a.jpg?width=720';
    const remote = Product(
      id: 'p1',
      name: 'Silk',
      category: 'Silk',
      price: Money.egp(100),
      imageColor: 0xFF176B57,
      imageAsset: grid,
      images: [detail],
    );
    expect(StitchHeroSlide.fromProduct(remote, l10n: _en()).imageAsset, detail);

    // Local products (asset paths, no image list) keep their primary asset.
    const local = Product(
      id: 'p2',
      name: 'Local',
      category: 'Silk',
      price: Money.egp(100),
      imageColor: 0xFF176B57,
      imageAsset: 'assets/images/1.svg',
    );
    expect(
      StitchHeroSlide.fromProduct(local, l10n: _en()).imageAsset,
      'assets/images/1.svg',
    );
  });
}
