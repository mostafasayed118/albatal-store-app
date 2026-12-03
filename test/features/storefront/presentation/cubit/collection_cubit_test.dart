import 'dart:async';

import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/collections_port.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/collection_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakePort implements CollectionsPort {
  _FakePort(this.results);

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

CollectionDetail _detail({String id = 'c-1', String name = 'Winter picks'}) =>
    CollectionDetail(
      collection: Collection(
        id: id,
        name: name,
        slug: id,
        sortOrder: 1,
      ),
    );

void main() {
  test('load emits loading then ready with the detail', () async {
    final gate = Completer<Result<CollectionDetail>>();
    final cubit = CollectionCubit(_FakePort([gate.future]));
    addTearDown(cubit.close);

    final future = cubit.load('c-1');
    expect(cubit.state.status, CollectionStatus.loading);

    gate.complete(Success(_detail()));
    await future;
    expect(cubit.state.status, CollectionStatus.ready);
    expect(cubit.state.detail!.collection.name, 'Winter picks');
  });

  test('a failure emits the error status and reload refetches', () async {
    final port = _FakePort([
      Future.value(const Failure(AppError('offline'))),
      Future.value(Success(_detail())),
    ]);
    final cubit = CollectionCubit(port);
    addTearDown(cubit.close);

    await cubit.load('c-1');
    expect(cubit.state.status, CollectionStatus.error);

    await cubit.reload();
    expect(port.reads, 2);
    expect(cubit.state.status, CollectionStatus.ready);
  });

  test('not_found maps to the terminal not-found status', () async {
    final cubit = CollectionCubit(_FakePort([
      Future.value(const Failure(AppError('missing', code: kFailureNotFound))),
    ]));
    addTearDown(cubit.close);

    await cubit.load('c-1');

    expect(cubit.state.status, CollectionStatus.notFound);
  });

  test('a late response for an older id is dropped', () async {
    final first = Completer<Result<CollectionDetail>>();
    final port = _FakePort([
      first.future,
      Future.value(Success(_detail(id: 'c-2', name: 'Spring picks'))),
    ]);
    final cubit = CollectionCubit(port);
    addTearDown(cubit.close);

    final stale = cubit.load('c-1');
    await cubit.load('c-2');
    first.complete(Success(_detail()));
    await stale;

    expect(cubit.state.status, CollectionStatus.ready);
    expect(cubit.state.detail!.collection.name, 'Spring picks');
    expect(port.reads, 2);
  });

  test('a response after close does not throw', () async {
    final gate = Completer<Result<CollectionDetail>>();
    final cubit = CollectionCubit(_FakePort([gate.future]));

    final future = cubit.load('c-1');
    await cubit.close();
    gate.complete(Success(_detail()));

    await expectLater(future, completes);
  });
}
