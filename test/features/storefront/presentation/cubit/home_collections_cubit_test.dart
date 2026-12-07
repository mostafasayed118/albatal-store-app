import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/collections_port.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/home_collections_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/products_data.dart';

final class _FakeCollectionsPort implements CollectionsPort {
  _FakeCollectionsPort(this.result);

  final Result<List<CollectionDetail>> result;

  @override
  Future<Result<List<CollectionDetail>>> fetchActiveCollections() async =>
      result;

  @override
  Future<Result<CollectionDetail>> fetchCollection(String collectionId) async =>
      const Failure(AppError('not used by the cubit'));
}

CollectionDetail _detail(String id, {int members = 2}) => CollectionDetail(
      collection: Collection(id: id, name: id, slug: id, sortOrder: 1),
      products: products.take(members).toList(),
    );

void main() {
  test('keeps only non-empty collections in server order', () async {
    final cubit = HomeCollectionsCubit(_FakeCollectionsPort(
      Success([_detail('empty', members: 0), _detail('full')]),
    ));
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.collections.map((d) => d.collection.id), ['full']);
  });

  test('a failed read resolves to the empty state', () async {
    final cubit = HomeCollectionsCubit(
      _FakeCollectionsPort(const Failure(AppError('offline'))),
    );
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.collections, isEmpty);
  });
}
