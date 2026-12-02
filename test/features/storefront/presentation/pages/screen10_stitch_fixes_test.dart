import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/details_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/details_hero_gallery.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/memory_storefront_persistence.dart';
import '../../../../helpers/noop_share_services.dart';

const _product = Product(
  id: 'silk-01',
  name: 'Royal Emerald Silk',
  category: 'Silk',
  price: Money.egp(850),
  imageColor: 0xFF176B57,
  images: ['', '', '', ''],
  description: 'Heritage silk for the screen 10 fixes.',
  rating: 4.9,
  reviewCount: 124,
);

final class _SingleProductCatalog implements CatalogRepository {
  const _SingleProductCatalog();

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Success(_product);

  @override
  Product? findProductById(String id) => id == _product.id ? _product : null;

  @override
  Future<Result<List<Product>>> fetchProducts() async =>
      const Success([_product]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['Silk']);

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);

  @override
  List<String> get defaultCategories => const ['Silk'];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _pumpDetails(WidgetTester tester, ThemeData theme) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final store = MemoryStorefrontPersistence();
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => WishlistCubit(store)),
        BlocProvider(create: (_) => CartCubit(store)),
      ],
      child: DetailsPage(
        id: _product.id,
        catalogRepository: const _SingleProductCatalog(),
        whatsappShareService: const NoOpWhatsAppShareService(),
        shareService: const NoOpShareService(),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('authenticity note renders in Light and not in Dark',
      (tester) async {
    await _pumpDetails(tester, AppTheme.light());
    expect(find.byKey(const Key('details_authenticity_note')), findsOneWidget);
    expect(find.text('Loom Authenticity Guarantee'), findsOneWidget);

    await _pumpDetails(tester, AppTheme.dark());
    expect(find.byKey(const Key('details_authenticity_note')), findsNothing);
    expect(find.text('Loom Authenticity Guarantee'), findsNothing);
  });

  testWidgets('delivery note renders in Light and not in Dark', (tester) async {
    await _pumpDetails(tester, AppTheme.light());
    expect(find.byKey(const Key('details_express_delivery')), findsOneWidget);
    expect(find.text('Express Delivery'), findsOneWidget);
    expect(find.text('Returns'), findsOneWidget);

    await _pumpDetails(tester, AppTheme.dark());
    expect(find.byKey(const Key('details_express_delivery')), findsNothing);
    expect(find.text('Express Delivery'), findsNothing);
    expect(find.text('Returns'), findsOneWidget);
  });

  testWidgets('hero badge, counter and four thumbnails render in both themes',
      (tester) async {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await _pumpDetails(tester, theme);
      expect(find.text('Authentic Como Loom'), findsOneWidget);
      expect(find.text('Grade AAA'), findsOneWidget);
      expect(find.byKey(const Key('details_hero_counter')), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.byKey(const Key('details_hero_thumbnails')), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('details_hero_thumb_$i')), findsOneWidget);
      }
    }
  });

  testWidgets('hero counter updates when the carousel page changes',
      (tester) async {
    await _pumpDetails(tester, AppTheme.light());
    expect(find.text('1/4'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('2/4'), findsOneWidget);
  });

  testWidgets('hero gallery shows the fallback for an image-less product',
      (tester) async {
    const imageLess = Product(
      id: 'no-image',
      name: 'No Image Fabric',
      category: 'Silk',
      price: Money.egp(100),
      imageColor: 0xFF176B57,
    );
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: DetailsHeroGallery(product: imageLess)),
    ));
    await tester.pump();

    expect(find.byKey(const Key('details_hero_counter')), findsOneWidget);
    expect(find.text('1/1'), findsOneWidget);
    expect(find.byKey(const ValueKey('details_hero_thumb_0')), findsOneWidget);
  });
}
