import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/wishlist_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/fetch_related_stub.dart';
import '../../../../helpers/memory_storefront_persistence.dart';

const _p1 = Product(
  id: 'p1',
  name: 'Silk One',
  category: 'Silk',
  price: Money.egp(100),
  imageColor: 0xFF176B57,
);

const _p2 = Product(
  id: 'p2',
  name: 'Silk Two',
  category: 'Silk',
  price: Money.egp(200),
  imageColor: 0xFF302244,
);

class _TwoProductCatalog
    with FetchRelatedFromProducts
    implements CatalogRepository {
  @override
  Future<Result<List<Product>>> fetchProducts() async =>
      const Success([_p1, _p2]);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All']);

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    for (final product in const [_p1, _p2]) {
      if (product.id == id) return Success(product);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Product? findProductById(String id) {
    for (final product in const [_p1, _p2]) {
      if (product.id == id) return product;
    }
    return null;
  }

  @override
  List<String> get defaultCategories => const ['All'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

class _SeedWishlist implements WishlistRepository {
  _SeedWishlist(this.ids);

  final Set<String> ids;

  @override
  Future<Result<Set<String>>> readWishlist() async => Success({...ids});

  @override
  Future<Result<void>> writeWishlist(Set<String> ids) async =>
      const Success(null);
}

Widget _app(WishlistCubit wishlist, CatalogCubit catalog) {
  final persistence = MemoryStorefrontPersistence();
  final router = GoRouter(
    initialLocation: '/wishlist',
    routes: [
      GoRoute(path: '/wishlist', builder: (_, __) => const WishlistPage()),
      GoRoute(
        path: '/product/:id',
        builder: (_, __) => const Scaffold(body: Text('Product stub')),
      ),
      GoRoute(
        path: '/categories',
        builder: (_, __) => const Scaffold(body: Text('Categories stub')),
      ),
    ],
  );
  return MultiBlocProvider(
    providers: [
      BlocProvider.value(value: wishlist),
      BlocProvider.value(value: catalog),
      BlocProvider(create: (_) => CartCubit(persistence)),
    ],
    child: MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets('a newly saved id resolves after the first product rendered',
      (tester) async {
    final wishlist = WishlistCubit(_SeedWishlist({'p1'}));
    await wishlist.restore();
    final catalog = CatalogCubit(_TwoProductCatalog());
    // startFlash stays off: this test is about resolution, and an idle
    // 60s poll timer would fail the widget timer invariant.
    await catalog.loadFirstPage();
    addTearDown(wishlist.close);
    addTearDown(catalog.close);

    await tester.pumpWidget(_app(wishlist, catalog));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(wishlist.state.products.map((p) => p.id), ['p1']);

    wishlist.toggle('p2');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      wishlist.state.products.map((p) => p.id),
      containsAll(['p1', 'p2']),
    );
  });

  test('resolveProducts does not emit when nothing changed', () async {
    final wishlist = WishlistCubit(_SeedWishlist({'p1'}));
    await wishlist.restore();
    await wishlist.resolveProducts(const [_p1]);

    var emissions = 0;
    final sub = wishlist.stream.listen((_) => emissions++);
    await wishlist.resolveProducts(const [_p1]);
    await Future<void>.delayed(Duration.zero);

    expect(emissions, 0);
    await sub.cancel();
    await wishlist.close();
  });
}
