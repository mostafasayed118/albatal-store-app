import 'dart:async';

import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_catalog_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_collections_port.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_collections_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

final class _MockCollectionsPort extends Mock implements AdminCollectionsPort {}

final class _MockCatalogPort extends Mock implements AdminCatalogPort {}

void main() {
  late _MockCollectionsPort repository;
  late _MockCatalogPort catalog;

  setUp(() {
    repository = _MockCollectionsPort();
    catalog = _MockCatalogPort();
    when(() => catalog.getAllProducts())
        .thenAnswer((_) async => const Success(<AdminProduct>[]));
    when(() => repository.fetchCollections())
        .thenAnswer((_) async => const Success(<Collection>[]));
  });

  AdminCollectionsCubit build() => AdminCollectionsCubit(
        repository: repository,
        catalogRepository: catalog,
      );

  test('load combines collections and catalog candidates', () async {
    when(() => repository.fetchCollections()).thenAnswer(
      (_) async => const Success([
        Collection(id: 'c-1', name: 'Summer', slug: 'summer', sortOrder: 1),
      ]),
    );
    when(() => catalog.getAllProducts()).thenAnswer(
      (_) async => const Success([
        AdminProduct(
          id: 'p-1',
          name: 'Silk',
          slug: 'silk',
          categoryId: 'cat-1',
          categoryName: 'Silk',
          basePrice: Money(1000),
          isActive: true,
        ),
      ]),
    );

    final cubit = build();
    await cubit.load();

    expect(cubit.state.status, AdminCollectionsStatus.ready);
    expect(cubit.state.collections.single.name, 'Summer');
    expect(cubit.state.products.single.id, 'p-1');
    await cubit.close();
  });

  test('a failed collection read sets the error surface and its code',
      () async {
    when(() => repository.fetchCollections()).thenAnswer(
      (_) async => const Failure(AppError('offline', code: kFailureLoad)),
    );

    final cubit = build();
    await cubit.load();

    expect(cubit.state.status, AdminCollectionsStatus.error);
    expect(cubit.state.errorMessage, 'offline');
    expect(cubit.state.errorCode, kFailureLoad);
    await cubit.close();
  });

  test('save upserts, replaces membership, then reloads the list', () async {
    when(() => repository.upsertCollection(
          id: null,
          name: 'Summer',
          slug: 'summer',
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).thenAnswer((_) async => const Success('c-1'));
    when(() => repository.setCollectionProducts('c-1', ['p-1', 'p-2']))
        .thenAnswer((_) async => const Success(null));
    when(() => repository.fetchCollections()).thenAnswer(
      (_) async => const Success([
        Collection(id: 'c-1', name: 'Summer', slug: 'summer', sortOrder: 1),
      ]),
    );

    final cubit = build();
    await cubit.load();
    final saved = await cubit.save(
      name: 'Summer',
      slug: 'summer',
      productIds: const ['p-1', 'p-2'],
    );

    expect(saved.saved, isTrue);
    expect(saved.id, 'c-1');
    verifyInOrder([
      () => repository.upsertCollection(
            id: null,
            name: 'Summer',
            slug: 'summer',
            description: null,
            imageUrl: null,
            sortOrder: 0,
            isActive: true,
          ),
      () => repository.setCollectionProducts('c-1', ['p-1', 'p-2']),
      () => repository.fetchCollections(),
    ]);
    expect(cubit.state.collections.single.id, 'c-1');
    expect(cubit.state.saving, isFalse);
    await cubit.close();
  });

  test('a second save while the first is in flight is dropped', () async {
    final gate = Completer<Result<String>>();
    when(() => repository.upsertCollection(
          id: null,
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).thenAnswer((_) => gate.future);
    when(() => repository.setCollectionProducts('c-1', const <String>[]))
        .thenAnswer((_) async => const Success(null));

    final cubit = build();
    await cubit.load();
    final first = cubit.save(name: 'Summer', productIds: const []);
    final second = await cubit.save(name: 'Summer', productIds: const []);

    expect(second.saved, isFalse, reason: 'the serialized write drops the tap');
    expect(second.id, isNull);
    verify(() => repository.upsertCollection(
          id: null,
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).called(1);

    gate.complete(const Success('c-1'));
    expect((await first).saved, isTrue);
    await cubit.close();
  });

  test('a failed upsert keeps the list and never replaces membership',
      () async {
    when(() => repository.upsertCollection(
          id: null,
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).thenAnswer(
      (_) async => const Failure(AppError('nope', code: kFailureSave)),
    );

    final cubit = build();
    await cubit.load();
    final saved = await cubit.save(name: 'Summer', productIds: const []);

    expect(saved.saved, isFalse);
    expect(saved.id, isNull);
    expect(cubit.state.saveError, 'nope');
    expect(cubit.state.saveErrorCode, kFailureSave);
    expect(cubit.state.status, AdminCollectionsStatus.ready);
    verifyNever(
        () => repository.setCollectionProducts('c-1', const <String>[]));
    await cubit.close();
  });

  test('a create whose membership write fails returns its id for the retry',
      () async {
    when(() => repository.upsertCollection(
          id: null,
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).thenAnswer((_) async => const Success('c-9'));
    when(() => repository.upsertCollection(
          id: 'c-9',
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).thenAnswer((_) async => const Success('c-9'));
    var membershipCalls = 0;
    when(() => repository.setCollectionProducts('c-9', const ['p-1']))
        .thenAnswer((_) async => ++membershipCalls == 1
            ? const Failure(AppError('nope', code: kFailureSave))
            : const Success(null));

    final cubit = build();
    await cubit.load();

    final first = await cubit.save(name: 'Summer', productIds: const ['p-1']);
    expect(first.saved, isFalse);
    expect(first.id, 'c-9',
        reason: 'the inserted row exists, so the editor must keep its id');

    // The editor adopts first.id: retrying updates instead of re-inserting
    // (a second insert would hit the unique name).
    final retry = await cubit.save(
      id: first.id,
      name: 'Summer',
      productIds: const ['p-1'],
    );
    expect(retry.saved, isTrue);
    verify(() => repository.upsertCollection(
          id: 'c-9',
          name: 'Summer',
          slug: null,
          description: null,
          imageUrl: null,
          sortOrder: 0,
          isActive: true,
        )).called(1);
    await cubit.close();
  });

  test('setActive updates the row in place and drops a double tap', () async {
    when(() => repository.fetchCollections()).thenAnswer(
      (_) async => const Success([
        Collection(
            id: 'c-1',
            name: 'Summer',
            slug: 'summer',
            sortOrder: 1,
            isActive: true),
      ]),
    );
    final gate = Completer<Result<void>>();
    when(() => repository.setCollectionActive('c-1', false))
        .thenAnswer((_) => gate.future);

    final cubit = build();
    await cubit.load();
    unawaited(cubit.setActive('c-1', false));
    unawaited(cubit.setActive('c-1', false));

    verify(() => repository.setCollectionActive('c-1', false)).called(1);

    gate.complete(const Success(null));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.collections.single.isActive, isFalse);
    await cubit.close();
  });

  test('a failed publish leaves the row unchanged and reports the save error',
      () async {
    when(() => repository.fetchCollections()).thenAnswer(
      (_) async => const Success([
        Collection(id: 'c-1', name: 'Summer', slug: 'summer', sortOrder: 1),
      ]),
    );
    when(() => repository.setCollectionActive('c-1', false)).thenAnswer(
      (_) async => const Failure(AppError('nope', code: kFailureSave)),
    );

    final cubit = build();
    await cubit.load();
    await cubit.setActive('c-1', false);

    expect(cubit.state.collections.single.isActive, isTrue);
    expect(cubit.state.saveErrorCode, kFailureSave);
    await cubit.close();
  });

  test('productIds delegates to the port for the edit prefill', () async {
    when(() => repository.fetchCollectionProductIds('c-1'))
        .thenAnswer((_) async => const Success(['p-2', 'p-1']));

    final cubit = build();
    final result = await cubit.productIds('c-1');

    expect(result, const Success<List<String>>(['p-2', 'p-1']));
    await cubit.close();
  });
}
