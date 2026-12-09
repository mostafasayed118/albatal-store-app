import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/catalog_memory_cache.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_facets_catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_paging_catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _FakeRpc extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpc(this.value);

  final Object? value;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic value) onValue, {
    Function? onError,
  }) =>
      Future.value(value).then(onValue, onError: onError);
}

class _ProductsBuilder extends Fake implements SupabaseQueryBuilder {
  _ProductsBuilder(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  PostgrestFilterBuilder<PostgrestList> select([String columns = '*']) =>
      _FilterBuilder(rows);
}

class _FilterBuilder extends Fake
    implements PostgrestFilterBuilder<PostgrestList> {
  _FilterBuilder(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  PostgrestFilterBuilder<PostgrestList> inFilter(
          String column, List<dynamic> values) =>
      this;

  @override
  PostgrestFilterBuilder<PostgrestList> eq(String column, Object value) => this;

  @override
  PostgrestFilterBuilder<PostgrestList> order(
    String column, {
    bool ascending = false,
    bool nullsFirst = false,
    String? referencedTable,
  }) =>
      this;

  @override
  PostgrestTransformBuilder<PostgrestList> limit(
    int count, {
    String? referencedTable,
  }) =>
      this;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(PostgrestList value) onValue, {
    Function? onError,
  }) =>
      Future.value(rows).then(onValue, onError: onError);
}

const _alphaId = '11111111-1111-1111-1111-111111111111';

Map<String, dynamic> _row(String id, String name) => {
      'id': id,
      'name': name,
      'base_price': 10000,
      'created_at': '2026-01-01T00:00:00Z',
      'description': 'desc',
      'categories': {'name': 'Silk'},
      'product_variants': [
        {
          'product_id': id,
          'size': '2m',
          'color': 'Emerald',
          'stock': 3,
          'price_override': null,
          'is_remnant': false,
        }
      ],
      'product_images': <Map<String, dynamic>>[],
    };

Product _product(String id, String name) => Product(
      id: id,
      name: name,
      category: 'Silk',
      price: const Money(10000),
      imageColor: 0xFF112233,
    );

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue('');
  });

  group('CatalogMemoryCache', () {
    test('setCache indexes by id, stamps freshness and bumps generation', () {
      final cache = CatalogMemoryCache();
      final gen0 = cache.generation;

      cache.setCache([_product(_alphaId, 'Alpha')]);

      expect(cache.findById(_alphaId)?.name, 'Alpha');
      expect(cache.findById('missing'), isNull);
      expect(cache.isFresh, isTrue);
      expect(cache.generation, gen0 + 1);
      expect(cache.lastPageTruncated, isFalse);
    });

    test('rememberProducts appends only new ids without bumping generation',
        () {
      final cache = CatalogMemoryCache();
      cache.setCache([_product(_alphaId, 'Alpha')]);
      final generation = cache.generation;

      final additions = cache.rememberProducts([
        _product(_alphaId, 'Alpha duplicate'),
        _product('22222222-2222-2222-2222-222222222222', 'Beta'),
      ]);

      expect(
          additions.map((p) => p.id), ['22222222-2222-2222-2222-222222222222']);
      expect(cache.generation, generation);
      expect(cache.products!.map((p) => p.id),
          [_alphaId, '22222222-2222-2222-2222-222222222222']);
      expect(cache.findById(_alphaId)?.name, 'Alpha');
    });
  });

  group('split repositories share one cache generation', () {
    test('setCache invalidates the paging repository page cache', () async {
      final client = _MockClient();
      var rpcCalls = 0;
      when(() => client.from(any()))
          .thenAnswer((_) => _ProductsBuilder([_row(_alphaId, 'Alpha')]));
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) {
        rpcCalls++;
        return _FakeRpc([
          {'id': _alphaId},
        ]);
      });
      final cache = CatalogMemoryCache();
      final paging = SupabasePagingCatalogRepository(
        client: client,
        cache: cache,
        storageService: StorageService(client: client),
        legacyFetchProducts: ({int limit = 100}) async =>
            const Success(<Product>[]),
      );

      final first =
          (await paging.fetchCatalogPage() as Success<CatalogPage>).value;
      expect(first.products.map((p) => p.id), [_alphaId]);
      await paging.fetchCatalogPage();
      expect(rpcCalls, 1, reason: 'second identical page is cache-served');

      // The core fetch path replaces the snapshot through the same cache;
      // the paging cache must not keep serving the pre-replacement page.
      cache.setCache(
          [_product('33333333-3333-3333-3333-333333333333', 'Gamma')]);
      await paging.fetchCatalogPage();
      expect(rpcCalls, 2,
          reason: 'setCache invalidates cached pages via generation');
    });

    test('setCache invalidates the facets repository cache', () async {
      final client = _MockClient();
      var rpcCalls = 0;
      when(() => client.rpc('catalog_facets', params: any(named: 'params')))
          .thenAnswer((_) {
        rpcCalls++;
        return _FakeRpc({
          'total': 1,
          'price_min': 100,
          'price_max': 200,
          'colors': <String>[],
          'categories': <String, int>{},
        });
      });
      final cache = CatalogMemoryCache();
      final facets = SupabaseFacetsCatalogRepository(
        client: client,
        cache: cache,
      );

      await facets.fetchCatalogFacets();
      await facets.fetchCatalogFacets();
      expect(rpcCalls, 1, reason: 'second identical facets query is cached');

      cache.setCache([_product(_alphaId, 'Alpha')]);
      await facets.fetchCatalogFacets();
      expect(rpcCalls, 2,
          reason: 'setCache invalidates cached facets via generation');
    });
  });
}
