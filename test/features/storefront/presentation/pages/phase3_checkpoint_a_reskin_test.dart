import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/recent_searches_store.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/recent_searches_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/reorder_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/cart_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/details_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/filter_sheet.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_category_chips.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_hero_carousel.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_primary_cta.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_product_grid_card.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_search_bar.dart';
import 'package:al_batal_elite/shared/components/stitch/wishlist_heart.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/local_catalog_repository.dart';
import '../../../../helpers/fetch_related_stub.dart';
import '../../../../helpers/memory_storefront_persistence.dart';
import '../../../../helpers/noop_share_services.dart';

class _Catalog with FetchRelatedFromProducts implements CatalogRepository {
  const _Catalog();
  @override
  Future<Result<List<Product>>> fetchProducts() async => const Success([
        Product(
          id: 'silk-01',
          name: 'Royal Emerald Silk',
          category: 'Silk',
          price: Money.egp(1290),
          imageColor: 0xFF176B57,
          rating: 4.8,
          reviewCount: 124,
        ),
      ]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All', 'Silk']);

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('not found'));

  @override
  Product? findProductById(String id) => null;

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);

  @override
  List<String> get defaultCategories => const ['All', 'Silk'];
}

class _NoRecentSearches implements RecentSearchesStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoCatalog implements CatalogRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('Phase 3 Checkpoint A wiring', () {
    testWidgets('screen 10 renders hero carousel, heart and Stitch CTA',
        (tester) async {
      final store = MemoryStorefrontPersistence();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => WishlistCubit(store)),
            BlocProvider(create: (_) => CartCubit(store)),
          ],
          child: DetailsPage(
            id: 'silk-01',
            catalogRepository: LocalCatalogRepository(),
            whatsappShareService: const NoOpWhatsAppShareService(),
            shareService: const NoOpShareService(),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(StitchHeroCarousel), findsOneWidget);
      expect(find.byType(WishlistHeart), findsOneWidget);
      expect(find.byType(StitchPrimaryCta), findsOneWidget);

      final heart = find.byType(WishlistHeart);
      await tester.ensureVisible(heart);
      await tester.tap(heart);
      await tester.pump();
      expect(
        tester
            .element(find.byType(DetailsPage))
            .read<WishlistCubit>()
            .state
            .ids,
        contains('silk-01'),
      );

      await tester.tap(find.byType(StitchPrimaryCta));
      await tester.pump();
      expect(
        tester.element(find.byType(DetailsPage)).read<CartCubit>().state.items,
        hasLength(1),
      );
    });

    testWidgets(
        'screen 12 renders search, chips, grid card and filter/sort pills',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final store = MemoryStorefrontPersistence();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => CatalogCubit(const _Catalog())..load()),
            BlocProvider(create: (_) => WishlistCubit(store)),
            BlocProvider(create: (_) => CartCubit(store)),
            BlocProvider<ReorderCubit>(
              create: (_) => ReorderCubit(
                catalog: _NoCatalog(),
                addToCart: (_, {color = '', length = '', quantity = 1}) {},
              ),
            ),
            BlocProvider<RecentSearchesCubit>(
              create: (_) => RecentSearchesCubit(store: _NoRecentSearches()),
            ),
          ],
          child: const CatalogPage(),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(StitchSearchBar), findsOneWidget);
      expect(find.byType(StitchCategoryChips), findsOneWidget);
      expect(find.byType(StitchProductGridCard), findsOneWidget);
      expect(find.byType(WishlistHeart), findsOneWidget);
      expect(find.byKey(const ValueKey('catalogFilterPill')), findsOneWidget);
      expect(find.byKey(const ValueKey('catalogSortPill')), findsOneWidget);

      // The pill's page-level callback opens the Stitch filter sheet.
      await tester.tap(find.byKey(const ValueKey('catalogFilterPill')));
      await tester.pumpAndSettle();
      expect(find.byType(FilterSheet), findsOneWidget);
    });

    testWidgets('hero dots jump directly when animations are disabled',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: StitchHeroCarousel(
            slides: const [
              StitchHeroSlide(eyebrow: 'Silk', title: 'A'),
              StitchHeroSlide(eyebrow: 'Silk', title: 'B'),
            ],
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.bySemanticsLabel('Go to slide 2'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('cart renders ORDER SUMMARY and the Stitch checkout CTA',
        (tester) async {
      final store = MemoryStorefrontPersistence();
      final cart = CartCubit(store);
      addTearDown(cart.close);
      cart.add(const Product(
        id: 'silk-01',
        name: 'Royal Emerald Silk',
        category: 'Silk',
        price: Money.egp(1290),
        imageColor: 0xFF176B57,
      ));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: cart),
            BlocProvider(create: (_) => WishlistCubit(store)),
          ],
          child: const CartPage(),
        ),
      ));
      await tester.pump();

      expect(find.text('ORDER SUMMARY'), findsOneWidget);
      expect(find.byType(StitchPrimaryCta), findsOneWidget);
    });
  });
}
