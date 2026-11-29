import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart'
    as domain;
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/recent_searches_store.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/recent_searches_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/search_suggestions_bar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_category_chips.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(int i) => Product(
      id: 'p$i',
      name: 'Product $i',
      category: 'Silk',
      price: const Money.egp(100),
      imageColor: 0xFF888888,
      sizes: const ['2m'],
      colors: const ['Emerald'],
      stock: const {'Emerald-2m': 3},
    );

class _ScrollPaging
    implements
        CatalogRepository,
        CatalogPagingRepository,
        CatalogFacetsRepository {
  _ScrollPaging({this.failJump = false, this.serverSuggestions = const []});

  final bool failJump;
  final List<String> serverSuggestions;
  final firstPage = List.generate(30, _product);
  int pageCalls = 0;

  @override
  Future<Result<domain.CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    domain.CatalogCursor? cursor,
    int limit = 24,
  }) {
    pageCalls++;
    if (pageCalls == 1) {
      return Future.value(Success(domain.CatalogPage(
        products: firstPage,
        hasMore: true,
        nextCursor: const domain.CatalogCursor(id: 'p29'),
      )));
    }
    if (failJump && pageCalls >= 3) {
      return Future.value(
          const Failure(AppError('offline', code: 'load_failed')));
    }
    return Future.value(Success(domain.CatalogPage(
      products: [_product(99)],
      hasMore: false,
    )));
  }

  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) async =>
      const Success(CatalogFacets(
        minPrice: Money.zero,
        maxPrice: Money.egp(1000),
        colors: ['Silk'],
        categoryCounts: {'Silk': 48},
        total: 48,
      ));

  @override
  Future<Result<List<Product>>> fetchProductsByIds(
          Iterable<String> ids) async =>
      Success(ids.map(findProductById).whereType<Product>().toList());

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) async =>
      Success(serverSuggestions);

  @override
  Future<Result<List<Product>>> fetchProducts() async => Success(firstPage);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All', 'Silk']);

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      Success(firstPage.first);

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async =>
      const Success([]);

  @override
  Product? findProductById(String id) {
    for (final product in firstPage) {
      if (product.id == id) return product;
    }
    return null;
  }

  @override
  List<String> get defaultCategories => const ['Silk'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success([]);
}

class _WishlistRepo implements WishlistRepository {
  @override
  Future<Result<Set<String>>> readWishlist() async => const Success({});

  @override
  Future<Result<void>> writeWishlist(Set<String> ids) async =>
      const Success(null);
}

class _NoRecentSearches implements RecentSearchesStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _harness(_ScrollPaging repo) => MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => CatalogCubit(repo)..load()),
          BlocProvider(create: (_) => WishlistCubit(_WishlistRepo())),
          BlocProvider(
              create: (_) => RecentSearchesCubit(store: _NoRecentSearches())),
        ],
        child: const CatalogPage(),
      ),
    );

void main() {
  testWidgets('numbered pagination renders pages and Next loads page two',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _ScrollPaging();
    await tester.pumpWidget(_harness(repo));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('catalogPage_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalogPage_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalogPage_2')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalogNextPage')), findsOneWidget);

    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    expect(cubit.pageSizeInUse, 12);
    expect(cubit.state.totalPages, 4);

    await tester.tap(find.byKey(const ValueKey('catalogNextPage')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cubit.state.pageIndex, 1);

    // Jumping back to an already-fetched page reuses the cached page.
    await tester.tap(find.byKey(const ValueKey('catalogPage_0')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cubit.state.pageIndex, 0);
  });

  testWidgets('a failed page jump keeps the loaded grid', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _ScrollPaging(failJump: true);
    await tester.pumpWidget(_harness(repo));
    await tester.pump(const Duration(milliseconds: 300));

    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    await tester.tap(find.byKey(const ValueKey('catalogPage_1')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(cubit.state.loadMoreError, isTrue);
    expect(cubit.state.pageIndex, 0);
    expect(cubit.state.allProducts, isNotEmpty);
  });

  testWidgets('server suggestions render and a category chip applies a filter',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _ScrollPaging(serverSuggestions: const ['Server Silk']);
    await tester.pumpWidget(_harness(repo));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(find.byType(TextField).first, 'si');
    await tester.pump(const Duration(milliseconds: 400));
    // The query resets the cursor and reloads page one; the fake resolves it
    // immediately so the page leaves the skeleton and renders suggestions.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(SearchSuggestionsBar),
        matching: find.text('Server Silk'),
      ),
      findsOneWidget,
    );

    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    final chip = find.descendant(
      of: find.byType(StitchCategoryChips),
      matching: find.text('Silk'),
    );
    await tester.tap(chip.first);
    await tester.pump(const Duration(milliseconds: 300));

    expect(cubit.state.filters.category, 'Silk');
  });

  testWidgets('Filter pill counts active filters live', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(_ScrollPaging()));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Filter (0)'), findsOneWidget);
    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    cubit.applyFilters(const CatalogFilters(
      category: 'Silk',
      colorFilter: 'Emerald',
      minRating: 4,
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Filter (3)'), findsOneWidget);

    cubit.applyFilters(const CatalogFilters(category: 'Silk'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Filter (1)'), findsOneWidget);
  });

  testWidgets('results line and Next disabled on the last page',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(_ScrollPaging()));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Showing 1-12 of 48 results'), findsOneWidget);
    expect(find.text('Curated Quality'), findsOneWidget);

    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    await cubit.loadPage(3);
    await tester.pump(const Duration(milliseconds: 300));
    expect(cubit.state.pageIndex, 3);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('catalogNextPage')))
          .onPressed,
      isNull,
    );
  });
}
