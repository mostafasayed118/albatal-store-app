import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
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

class _ScrollPaging implements CatalogRepository, CatalogPagingRepository {
  _ScrollPaging({this.failSecond = false, this.serverSuggestions = const []});

  final bool failSecond;
  final List<String> serverSuggestions;
  final firstPage = List.generate(30, _product);
  int pageCalls = 0;
  Completer<Result<domain.CatalogPage>>? second;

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
    if (failSecond && pageCalls == 2) {
      return Future.value(
          const Failure(AppError('offline', code: 'load_failed')));
    }
    second ??= Completer<Result<domain.CatalogPage>>();
    return second!.future;
  }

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

Future<void> _scrollToBottom(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
  await tester.pump();
}

void main() {
  testWidgets('scrolling to the end requests one more page and shows a footer',
      (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _ScrollPaging();
    await tester.pumpWidget(_harness(repo));
    await tester.pump(const Duration(milliseconds: 300));
    final preCubit =
        tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    expect(preCubit.state.hasMore, isTrue);

    await _scrollToBottom(tester);
    expect(repo.pageCalls, 2);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    repo.second!.complete(Success(domain.CatalogPage(
      products: [_product(99)],
      hasMore: false,
    )));
    await tester.pump(const Duration(milliseconds: 300));

    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    expect(cubit.state.allProducts, hasLength(31));
    expect(cubit.state.hasMore, isFalse);
  });

  testWidgets('a failed page shows Retry and keeps the loaded grid',
      (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = _ScrollPaging(failSecond: true);
    await tester.pumpWidget(_harness(repo));
    await tester.pump(const Duration(milliseconds: 300));

    await _scrollToBottom(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Retry'), findsOneWidget);
    final cubit = tester.element(find.byType(CatalogPage)).read<CatalogCubit>();
    expect(cubit.state.allProducts, hasLength(30));
    expect(cubit.state.loadMoreError, isTrue);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(repo.pageCalls, 3);
    repo.second!.complete(Success(domain.CatalogPage(
      products: [_product(99)],
      hasMore: false,
    )));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cubit.state.loadMoreError, isFalse);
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
    // The query resets the cursor and reloads page one; resolve that page so
    // the page leaves the skeleton and renders the suggestion bar.
    repo.second?.complete(Success(domain.CatalogPage(
      products: repo.firstPage,
      hasMore: false,
    )));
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
}
