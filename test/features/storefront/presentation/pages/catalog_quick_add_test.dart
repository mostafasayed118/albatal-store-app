import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/pricing/cut_length_pricing.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/recent_searches_store.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/recent_searches_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/catalog_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/fetch_related_stub.dart';
import '../../../../helpers/memory_storefront_persistence.dart';

class _Repo with FetchRelatedFromProducts implements CatalogRepository {
  const _Repo();

  @override
  Future<Result<List<Product>>> fetchProducts() async =>
      Success(List.of(products));

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      Success(List.of(categories));

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    for (final product in products) {
      if (product.id == id) return Success(product);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Product? findProductById(String id) {
    for (final product in products) {
      if (product.id == id) return product;
    }
    return null;
  }

  @override
  List<String> get defaultCategories => categories;

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);
}

class _Recent implements RecentSearchesStore {
  @override
  List<String> load() => const [];

  @override
  void record(String query) {}

  @override
  void clear() {}
}

void main() {
  testWidgets('catalog card quick add puts the product in the cart',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final catalog = CatalogCubit(const _Repo());
    final cart = CartCubit(MemoryStorefrontPersistence());
    addTearDown(catalog.close);
    addTearDown(cart.close);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: catalog),
          BlocProvider.value(value: cart),
          BlocProvider(create: (_) => RecentSearchesCubit(store: _Recent())),
          BlocProvider(
              create: (_) => WishlistCubit(MemoryStorefrontPersistence())),
        ],
        child: const CatalogPage(),
      ),
    ));
    await tester.pumpAndSettle();

    final product = products.firstWhere((p) => p.id == 'cotton-01');
    final quickAdd = find.byKey(ValueKey('catalogQuickAdd_${product.id}'));
    expect(quickAdd, findsOneWidget);

    await tester.tap(quickAdd);
    await tester.pumpAndSettle();

    expect(cart.state.items, hasLength(1));
    expect(cart.state.items.single.product.id, product.id);
    expect(cart.state.items.single.color, 'Natural');
    expect(cart.state.items.single.length, '1m');
  });

  test('add resolves the first in-stock variant when none is passed', () {
    const product = Product(
      id: 'sold-first',
      name: 'Sold First',
      category: 'Cotton',
      price: Money.egp(100),
      imageColor: 0xFF000000,
      colors: ['Sold', 'Live'],
      sizes: ['1m', '2m'],
      stock: {'Sold-1m': 0, 'Sold-2m': 0, 'Live-2m': 3},
    );
    final cart = CartCubit(MemoryStorefrontPersistence());
    addTearDown(cart.close);

    cart.add(product);

    expect(cart.state.items.single.color, 'Live');
    expect(cart.state.items.single.length, '2m');
  });

  test('add picks a metered cut for a sell-by-length product', () {
    const product = Product(
      id: 'metered',
      name: 'Metered',
      category: 'Cotton',
      price: Money.egp(100),
      imageColor: 0xFF000000,
      sellByLength: true,
      minCutMeters: 0.5,
      sizes: ['1m'],
      colors: ['Natural'],
      stock: {'Natural-1m': 6},
    );
    final cart = CartCubit(MemoryStorefrontPersistence());
    addTearDown(cart.close);

    cart.add(product);
    final item = cart.state.items.single;

    expect(item.length, '0.5');
    expect(item.cutMeters, 0.5);
  });
}
