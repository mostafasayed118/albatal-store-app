import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_catalog_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_collections_port.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_collections_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_collections_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/feedback_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

final class _MockCollectionsPort extends Mock implements AdminCollectionsPort {}

final class _MockCatalogPort extends Mock implements AdminCatalogPort {}

const _collection = Collection(
  id: 'c-1',
  name: 'Summer picks',
  slug: 'summer-picks',
  sortOrder: 1,
);

Widget _harness(AdminCollectionsCubit cubit) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AdminCollectionsPage(cubit: cubit),
    );

void main() {
  late _MockCollectionsPort repository;
  late _MockCatalogPort catalog;

  setUp(() {
    repository = _MockCollectionsPort();
    catalog = _MockCatalogPort();
    when(() => catalog.getAllProducts())
        .thenAnswer((_) async => const Success(<AdminProduct>[]));
  });

  testWidgets('empty list renders the collections empty state and the FAB',
      (tester) async {
    when(() => repository.fetchCollections())
        .thenAnswer((_) async => const Success(<Collection>[]));

    await tester.pumpWidget(_harness(AdminCollectionsCubit(
      repository: repository,
      catalogRepository: catalog,
    )));
    await tester.pump();
    await tester.pump();

    final view = tester.widget<FeedbackView>(find.byType(FeedbackView));
    expect(view.type, FeedbackViewType.empty);
    expect(find.text('Collections'), findsWidgets);
    expect(
        find.text('No collections yet. Create one to group products on '
            'the storefront.'),
        findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('a failed load offers a retry that reloads the list',
      (tester) async {
    var reads = 0;
    when(() => repository.fetchCollections()).thenAnswer((_) async {
      reads++;
      return reads == 1
          ? const Failure(AppError('offline'))
          : const Success(<Collection>[_collection]);
    });

    await tester.pumpWidget(_harness(AdminCollectionsCubit(
      repository: repository,
      catalogRepository: catalog,
    )));
    await tester.pump();
    await tester.pump();

    expect(find.text('offline'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(reads, 2);
    expect(find.text('Summer picks'), findsOneWidget);
  });

  testWidgets('the publish switch updates through the cubit', (tester) async {
    when(() => repository.fetchCollections())
        .thenAnswer((_) async => const Success(<Collection>[_collection]));
    when(() => repository.setCollectionActive('c-1', false))
        .thenAnswer((_) async => const Success(null));

    await tester.pumpWidget(_harness(AdminCollectionsCubit(
      repository: repository,
      catalogRepository: catalog,
    )));
    await tester.pump();
    await tester.pump();

    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump();

    verify(() => repository.setCollectionActive('c-1', false)).called(1);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('tapping a row opens the editor prefilled with membership',
      (tester) async {
    when(() => repository.fetchCollections())
        .thenAnswer((_) async => const Success(<Collection>[_collection]));
    when(() => repository.fetchCollectionProductIds('c-1'))
        .thenAnswer((_) async => const Success(['p-1']));

    await tester.pumpWidget(_harness(AdminCollectionsCubit(
      repository: repository,
      catalogRepository: catalog,
    )));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Summer picks'));
    await tester.pumpAndSettle();

    expect(find.text('Edit collection'), findsOneWidget);
    // The membership prefill arrives from the port, not from the row.
    expect(find.text('1 / 0'), findsOneWidget);
  });
}
