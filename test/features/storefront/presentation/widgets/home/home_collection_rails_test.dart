import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/collections_port.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/home/home_collection_rails.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../../fixtures/products_data.dart';

final class _FakeCollectionsPort implements CollectionsPort {
  _FakeCollectionsPort(this.result);

  final Result<List<CollectionDetail>> result;
  int reads = 0;

  @override
  Future<Result<List<CollectionDetail>>> fetchActiveCollections() async {
    reads++;
    return result;
  }

  @override
  Future<Result<CollectionDetail>> fetchCollection(String collectionId) async =>
      const Failure(AppError('not used by the rails'));
}

CollectionDetail _detail(String id, String name, {int members = 2}) =>
    CollectionDetail(
      collection: Collection(id: id, name: name, slug: name, sortOrder: 1),
      products: products.take(members).toList(),
    );

Widget _harness(CollectionsPort repository) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(
          body: SingleChildScrollView(
            child: HomeCollectionRails(repository: repository),
          ),
        ),
      ),
      GoRoute(
        path: '/collection/:id',
        builder: (_, state) =>
            Scaffold(body: Text('collection ${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/product/:id',
        builder: (_, state) =>
            Scaffold(body: Text('product ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: router,
  );
}

void main() {
  testWidgets('renders one rail per non-empty collection in server order',
      (tester) async {
    final visible = _detail('c-2', 'Winter picks', members: 2);

    final repo = _FakeCollectionsPort(Success([
      const CollectionDetail(
        collection: Collection(
            id: 'c-1', name: 'Summer picks', slug: 'summer', sortOrder: 1),
      ),
      visible,
    ]));
    await tester.pumpWidget(_harness(repo));
    await tester.pump();

    expect(find.text('Winter picks'), findsOneWidget);
    expect(find.text('Summer picks'), findsNothing,
        reason: 'an empty collection must not render an empty rail');
    expect(find.text(products[0].name), findsOneWidget);
    expect(find.text('View all'), findsOneWidget);
  });

  testWidgets('a failed read keeps the home page intact (renders nothing)',
      (tester) async {
    final repo = _FakeCollectionsPort(const Failure(AppError('offline')));
    await tester.pumpWidget(_harness(repo));
    await tester.pump();

    expect(repo.reads, 1);
    expect(find.text('offline'), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('View all opens the collection route', (tester) async {
    final repo = _FakeCollectionsPort(Success([_detail('c-2', 'Winter')]));
    await tester.pumpWidget(_harness(repo));
    await tester.pump();

    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();

    expect(find.text('collection c-2'), findsOneWidget);
  });

  testWidgets('a product card opens the product route', (tester) async {
    final repo = _FakeCollectionsPort(Success([_detail('c-2', 'Winter')]));
    await tester.pumpWidget(_harness(repo));
    await tester.pump();

    await tester.tap(find.text(products[0].name));
    await tester.pumpAndSettle();

    expect(find.text('product ${products[0].id}'), findsOneWidget);
  });
}
