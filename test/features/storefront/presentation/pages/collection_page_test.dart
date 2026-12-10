import 'dart:async';

import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/collections_port.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/collection_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/collection_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/feedback_view.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_product_grid_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/memory_storefront_persistence.dart';

final class _FakeCollectionsPort implements CollectionsPort {
  _FakeCollectionsPort(this.results);

  final List<Future<Result<CollectionDetail>>> results;
  int reads = 0;

  @override
  Future<Result<List<CollectionDetail>>> fetchActiveCollections() async =>
      const Success(<CollectionDetail>[]);

  @override
  Future<Result<CollectionDetail>> fetchCollection(String collectionId) {
    final result = results[reads.clamp(0, results.length - 1)];
    reads++;
    return result;
  }
}

final class _FakeWishlistRepo implements WishlistRepository {
  @override
  Future<Result<Set<String>>> readWishlist() async => const Success(<String>{});

  @override
  Future<Result<void>> writeWishlist(Set<String> ids) async =>
      const Success(null);
}

CollectionDetail _detail({int members = 2}) => CollectionDetail(
      collection: const Collection(
        id: 'c-1',
        name: 'Winter picks',
        slug: 'winter',
        sortOrder: 1,
      ),
      products: products.take(members).toList(),
    );

Widget _harness(
  CollectionsPort repository, {
  CartCubit? cart,
  WishlistCubit? wishlist,
}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => CollectionCubit(repository)..load('c-1')),
          if (cart != null) BlocProvider<CartCubit>.value(value: cart),
          if (wishlist != null)
            BlocProvider<WishlistCubit>.value(value: wishlist),
        ],
        child: const CollectionPage(),
      ),
    );

void main() {
  testWidgets('shows the loading view until the collection resolves',
      (tester) async {
    final gate = Completer<Result<CollectionDetail>>();
    final repo = _FakeCollectionsPort([gate.future]);

    await tester.pumpWidget(_harness(repo));
    expect(
      tester.widget<FeedbackView>(find.byType(FeedbackView)).type,
      FeedbackViewType.loading,
    );

    gate.complete(Success(_detail()));
    await tester.pump();
    await tester.pump();

    expect(find.text('Winter picks'), findsOneWidget);
    expect(find.byType(StitchProductGridCard), findsNWidgets(2));
  });

  testWidgets('a failed read shows the error view and retries through the port',
      (tester) async {
    final repo = _FakeCollectionsPort([
      Future.value(const Failure(AppError('offline'))),
      Future.value(Success(_detail(members: 1))),
    ]);

    await tester.pumpWidget(_harness(repo));
    await tester.pump();
    await tester.pump();

    expect(find.text('offline'), findsNothing,
        reason: 'the page localizes failure copy instead of leaking prose');
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(repo.reads, 2);
    expect(find.byType(StitchProductGridCard), findsOneWidget);
  });

  testWidgets('a missing collection is terminal, with no retry',
      (tester) async {
    final repo = _FakeCollectionsPort([
      Future.value(const Failure(AppError('missing', code: kFailureNotFound))),
    ]);

    await tester.pumpWidget(_harness(repo));
    await tester.pump();
    await tester.pump();

    expect(find.text('No results found'), findsOneWidget);
    expect(find.text('Retry'), findsNothing,
        reason: 'RLS hides the row, so a retry can never succeed');
    expect(repo.reads, 1);
  });

  testWidgets('an empty collection renders its own empty copy', (tester) async {
    final repo = _FakeCollectionsPort([
      Future.value(Success(_detail(members: 0))),
    ]);

    await tester.pumpWidget(_harness(repo));
    await tester.pump();
    await tester.pump();

    final view = tester.widget<FeedbackView>(find.byType(FeedbackView));
    expect(view.type, FeedbackViewType.empty);
    expect(find.text('No products in this collection yet.'), findsOneWidget);
    expect(find.byType(StitchProductGridCard), findsNothing);
  });

  testWidgets('cards carry wishlist + quick-add like catalog (P2-06)',
      (tester) async {
    final repo = _FakeCollectionsPort([
      Future.value(Success(_detail())),
    ]);
    final cart = CartCubit(MemoryStorefrontPersistence());
    final wishlist = WishlistCubit(_FakeWishlistRepo());
    addTearDown(cart.close);
    addTearDown(wishlist.close);
    await wishlist.restore();

    await tester.pumpWidget(_harness(repo, cart: cart, wishlist: wishlist));
    await tester.pump();
    await tester.pump();

    expect(find.byType(StitchProductGridCard), findsNWidgets(2));
    final quickAdd = find.byKey(const ValueKey('catalogQuickAdd_silk-01'));
    expect(quickAdd, findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border).first);
    await tester.pump();
    expect(wishlist.state.ids, contains('silk-01'));

    await tester.tap(quickAdd);
    await tester.pump();
    expect(cart.state.items, hasLength(1));
    expect(cart.state.items.single.product.id, 'silk-01');
  });
}
