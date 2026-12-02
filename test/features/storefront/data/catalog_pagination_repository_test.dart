import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/catalog_persistent_cache.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

class _LegacyBuilder extends Fake implements SupabaseQueryBuilder {
  _LegacyBuilder(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  PostgrestFilterBuilder<PostgrestList> select([String columns = '*']) =>
      _LegacyFilter(rows);
}

class _LegacyFilter extends Fake
    implements PostgrestFilterBuilder<PostgrestList> {
  _LegacyFilter(this.rows);

  final List<Map<String, dynamic>> rows;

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
      String column, List<dynamic> values) {
    return this;
  }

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

Map<String, dynamic> _row(String id, String name, int price, String at) => {
      'id': id,
      'name': name,
      'base_price': price,
      'created_at': at,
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

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue('');
  });

  group('fetchCatalogFacets', () {
    test('maps the jsonb payload and sends only the filter params', () async {
      final client = _MockClient();
      Map<String, dynamic>? sent;
      when(() => client.rpc('catalog_facets', params: any(named: 'params')))
          .thenAnswer((invocation) {
        sent = invocation.namedArguments[#params] as Map<String, dynamic>;
        return _FakeRpc({
          'total': 7,
          'price_min': 10000,
          'price_max': 90000,
          'colors': ['Emerald', 'Gold'],
          'categories': {'Silk': 4, 'Cotton': 3},
        });
      });
      final repo = SupabaseCatalogRepository(client: client);

      final result = await repo.fetchCatalogFacets(
        filters: const CatalogFilters(category: 'Silk', colorFilter: 'Gold'),
      );
      final facets = (result as Success<CatalogFacets>).value;

      expect(facets.total, 7);
      expect(facets.minPrice, const Money(10000));
      expect(facets.maxPrice, const Money(90000));
      expect(facets.colors, ['Emerald', 'Gold']);
      expect(facets.categoryCounts, {'Silk': 4, 'Cotton': 3});
      expect(sent?['p_category'], 'Silk');
      expect(sent?['p_color'], 'Gold');
      expect(sent?.containsKey('p_sort'), isFalse);
      expect(sent?.containsKey('p_cursor_id'), isFalse);
    });

    test('caches by the full filter signature', () async {
      final client = _MockClient();
      var calls = 0;
      when(() => client.rpc('catalog_facets', params: any(named: 'params')))
          .thenAnswer((_) {
        calls++;
        return _FakeRpc({
          'total': 1,
          'price_min': 100,
          'price_max': 200,
          'colors': <String>[],
          'categories': <String, int>{},
        });
      });
      final repo = SupabaseCatalogRepository(client: client);

      await repo.fetchCatalogFacets();
      await repo.fetchCatalogFacets();
      expect(calls, 1, reason: 'the second identical query is cached');

      await repo.fetchCatalogFacets(
        filters: const CatalogFilters(category: 'Cotton'),
      );
      expect(calls, 2, reason: 'a different filter signature is a new query');
    });

    test('malformed colors/categories degrade to empty collections', () async {
      final client = _MockClient();
      when(() => client.rpc('catalog_facets', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc({
                'total': 0,
                'price_min': 0,
                'price_max': 0,
                'colors': 'not-a-list',
                'categories': <String>[],
              }));
      final repo = SupabaseCatalogRepository(client: client);

      final facets =
          (await repo.fetchCatalogFacets() as Success<CatalogFacets>).value;

      expect(facets.colors, isEmpty);
      expect(facets.categoryCounts, isEmpty);
    });

    test('a missing RPC returns a Failure, never throws', () async {
      final client = _MockClient();
      when(() => client.rpc('catalog_facets', params: any(named: 'params')))
          .thenThrow(Exception('function not found'));
      final repo = SupabaseCatalogRepository(client: client);

      final result = await repo.fetchCatalogFacets();
      expect(result, isA<Failure<CatalogFacets>>());
    });
  });

  group('catalogPageParams', () {
    test('maps filters, sort and every cursor field', () {
      final params = SupabaseCatalogRepository.catalogPageParams(
        filters: const CatalogFilters(
          category: 'Silk',
          query: ' emerald ',
          sort: CatalogSort.priceHighToLow,
          colorFilter: 'Emerald',
          priceMin: Money(1000),
          priceMax: Money(9000),
          inStockOnly: true,
          sellByLengthOnly: true,
          minRating: 4,
          remnantsOnly: true,
        ),
        cursor: CatalogCursor(
          id: 'p1',
          name: 'Royal',
          priceMinorUnits: 129000,
          createdAt: DateTime.utc(2026, 1, 2),
        ),
        limit: 10,
      );

      expect(params['p_category'], 'Silk');
      expect(params['p_query'], 'emerald');
      expect(params['p_sort'], 'price_desc');
      expect(params['p_color'], 'Emerald');
      expect(params['p_min_price'], 1000);
      expect(params['p_max_price'], 9000);
      expect(params['p_in_stock'], isTrue);
      expect(params['p_sell_by_length'], isTrue);
      expect(params['p_min_rating'], 4);
      expect(params['p_remnants'], isTrue);
      expect(params['p_cursor_name'], 'Royal');
      expect(params['p_cursor_price'], 129000);
      expect(params['p_cursor_created'], '2026-01-02T00:00:00.000Z');
      expect(params['p_cursor_id'], 'p1');
      expect(params['p_limit'], 10);
    });

    test('first page sends null cursors', () {
      final params = SupabaseCatalogRepository.catalogPageParams(
        filters: const CatalogFilters(),
      );
      expect(params['p_cursor_id'], isNull);
      expect(params['p_cursor_name'], isNull);
      expect(params['p_cursor_price'], isNull);
      expect(params['p_cursor_created'], isNull);
      expect(params['p_sort'], 'featured');
    });
  });

  group('fetchCatalogPage', () {
    late _MockClient client;
    late SupabaseCatalogRepository repo;

    setUp(() {
      client = _MockClient();
      repo = SupabaseCatalogRepository(client: client);
      when(() => client.from(any())).thenAnswer((_) => _ProductsBuilder([
            _row('11111111-1111-1111-1111-111111111111', 'Alpha', 10000,
                '2026-01-01T00:00:00Z'),
            _row('22222222-2222-2222-2222-222222222222', 'Beta', 20000,
                '2026-01-02T00:00:00Z'),
          ]));
    });

    test('limit + 1 rows means hasMore and a cursor from the last kept row',
        () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'name': 'Alpha',
                  'base_price': 10000,
                  'created_at': '2026-01-01T00:00:00Z',
                },
                {
                  'id': '22222222-2222-2222-2222-222222222222',
                  'name': 'Beta',
                  'base_price': 20000,
                  'created_at': '2026-01-02T00:00:00Z',
                },
              ]));

      final result = await repo.fetchCatalogPage(limit: 1);
      final page = result.when(success: (p) => p, failure: (_) => null);

      expect(page, isNotNull);
      expect(page!.products, hasLength(1));
      expect(page.hasMore, isTrue);
      expect(page.nextCursor?.id, '11111111-1111-1111-1111-111111111111');
      expect(page.nextCursor?.name, 'Alpha');
      expect(page.nextCursor?.priceMinorUnits, 10000);
    });

    test('exactly limit rows means the last page', () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'name': 'Alpha',
                  'base_price': 10000,
                  'created_at': '2026-01-01T00:00:00Z',
                },
                {
                  'id': '22222222-2222-2222-2222-222222222222',
                  'name': 'Beta',
                  'base_price': 20000,
                  'created_at': '2026-01-02T00:00:00Z',
                },
              ]));

      final result = await repo.fetchCatalogPage(limit: 2);
      final page = result.when(success: (p) => p, failure: (_) => null);

      expect(page!.products, hasLength(2));
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, isNull);
    });

    test('a repeated page is served from the query cache', () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'name': 'Alpha',
                  'base_price': 10000,
                  'created_at': '2026-01-01T00:00:00Z',
                },
              ]));

      final first = await repo.fetchCatalogPage(limit: 1);
      final second = await repo.fetchCatalogPage(limit: 1);

      expect(first, isA<Success<CatalogPage>>());
      expect(second, isA<Success<CatalogPage>>());
      verify(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .called(1);
    });

    test('no rows returns an empty last page', () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc(<dynamic>[]));

      final result = await repo.fetchCatalogPage();
      final page = result.when(success: (p) => p, failure: (_) => null);

      expect(page!.products, isEmpty);
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, isNull);
    });
  });

  group('pre-migration fallback', () {
    test('a missing catalog_page_ids RPC falls back to the legacy page',
        () async {
      final client = _MockClient();
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenThrow(Exception('function not found'));
      when(() => client.from(any())).thenAnswer((_) => _LegacyBuilder([
            _row('11111111-1111-1111-1111-111111111111', 'Alpha', 10000,
                '2026-01-01T00:00:00Z'),
          ]));

      final repo = SupabaseCatalogRepository(client: client);
      final result = await repo.fetchCatalogPage();

      expect(result, isA<Success<CatalogPage>>());
      final page = (result as Success<CatalogPage>).value;
      expect(page.products.single.name, 'Alpha');
      expect(page.hasMore, isFalse);
    });

    test('an empty id list returns an empty product list', () async {
      final client = _MockClient();
      final repo = SupabaseCatalogRepository(client: client);
      final result = await repo.fetchProductsByIds(const []);
      expect(result, isA<Success<List<Product>>>());
      expect((result as Success<List<Product>>).value, isEmpty);
    });
  });

  group('fetchSearchSuggestions', () {
    test('maps name rows', () async {
      final client = _MockClient();
      when(() => client.rpc('search_suggestions', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {'name': 'Royal Silk'},
                {'name': 'Emerald Silk'},
              ]));
      final repo = SupabaseCatalogRepository(client: client);

      final result = await repo.fetchSearchSuggestions('silk');
      expect(result.when(success: (s) => s, failure: (_) => null),
          ['Royal Silk', 'Emerald Silk']);
    });
  });

  group('cache keys and offline degradation', () {
    late _MockClient client;
    late SupabaseCatalogRepository repo;

    setUp(() {
      client = _MockClient();
      repo = SupabaseCatalogRepository(client: client);
      when(() => client.from(any())).thenAnswer((_) => _ProductsBuilder([
            _row('11111111-1111-1111-1111-111111111111', 'Alpha', 10000,
                '2026-01-01T00:00:00Z'),
            _row('22222222-2222-2222-2222-222222222222', 'Beta', 20000,
                '2026-01-02T00:00:00Z'),
          ]));
    });

    test('cursor + sort modes produce distinct requests', () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'name': 'Alpha',
                  'base_price': 10000,
                  'created_at': '2026-01-01T00:00:00Z',
                },
              ]));
      final cursor = CatalogCursor(
        id: 'p1',
        name: 'Alpha',
        priceMinorUnits: 10000,
        createdAt: DateTime.utc(2026, 1, 1),
      );

      await repo.fetchCatalogPage(
        filters: const CatalogFilters(sort: CatalogSort.name),
        cursor: cursor,
      );
      await repo.fetchCatalogPage(
        filters: const CatalogFilters(sort: CatalogSort.newest),
        cursor: cursor,
      );

      verify(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .called(2);
    });

    test('rows without mapped products still yield a cursor from the last row',
        () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpc([
                {
                  'id': '11111111-1111-1111-1111-111111111111',
                  'name': 'Alpha',
                  'base_price': 10000,
                  'created_at': '2026-01-01T00:00:00Z',
                },
                {
                  'id': '22222222-2222-2222-2222-222222222222',
                  'name': 'Beta',
                  'base_price': 20000,
                  'created_at': '2026-01-02T00:00:00Z',
                },
              ]));
      when(() => client.from(any())).thenAnswer((_) => _ProductsBuilder([]));

      final result = await repo.fetchCatalogPage(limit: 1);
      final page = (result as Success<CatalogPage>).value;

      expect(page.products, isEmpty);
      expect(page.hasMore, isTrue);
      expect(page.nextCursor?.name, 'Alpha');
    });

    test('a failed first page restores the persistent cache', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await persistCatalogCache(prefs, [
        const Product(
          id: 'p1',
          name: 'Cached Silk',
          category: 'Silk',
          price: Money.egp(100),
          imageColor: 0xFF888888,
          sizes: ['2m'],
          colors: ['Emerald'],
          stock: {'Emerald-2m': 2},
        ),
      ]);
      final cached = SupabaseCatalogRepository(
        client: client,
        preferences: prefs,
      );
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenThrow(Exception('rpc missing'));
      when(() => client.from(any())).thenThrow(Exception('offline'));

      final result = await cached.fetchCatalogPage();
      final page = (result as Success<CatalogPage>).value;

      expect(page.products.single.name, 'Cached Silk');
      expect(page.hasMore, isFalse);
    });

    test('a failed first page degrades to the in-memory cache', () async {
      await repo.fetchProducts(); // primes the in-memory cache
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenThrow(Exception('rpc missing'));
      when(() => client.from(any())).thenThrow(Exception('offline'));

      final result = await repo.fetchCatalogPage();
      final page = (result as Success<CatalogPage>).value;

      expect(page.products, hasLength(2));
      expect(page.hasMore, isFalse);
    });

    test('a failed cursor page returns a failure, not a fallback', () async {
      when(() => client.rpc('catalog_page_ids', params: any(named: 'params')))
          .thenThrow(Exception('rpc missing'));

      final result = await repo.fetchCatalogPage(
        cursor: const CatalogCursor(id: 'p1'),
      );

      expect(result, isA<Failure<CatalogPage>>());
    });

    test('fully cached ids resolve without a network call', () async {
      await repo.fetchProducts();

      final result = await repo
          .fetchProductsByIds(const ['11111111-1111-1111-1111-111111111111']);

      expect((result as Success<List<Product>>).value.single.name, 'Alpha');
    });

    test('a partial network failure keeps the cached ids', () async {
      await repo.fetchProducts();
      when(() => client.from(any())).thenThrow(Exception('offline'));

      final result = await repo.fetchProductsByIds(const [
        '11111111-1111-1111-1111-111111111111',
        '99999999-9999-9999-9999-999999999999',
      ]);

      expect((result as Success<List<Product>>).value.single.name, 'Alpha');
    });

    test('an uncached id with a failing network returns a failure', () async {
      when(() => client.from(any())).thenThrow(Exception('offline'));

      final result = await repo
          .fetchProductsByIds(const ['99999999-9999-9999-9999-999999999999']);

      expect(result, isA<Failure<List<Product>>>());
    });

    test('a later id fetch extends the snapshot without dropping page one',
        () async {
      await repo.fetchProducts();
      const laterId = '99999999-9999-9999-9999-999999999999';
      when(() => client.from(any())).thenAnswer((_) => _ProductsBuilder([
            _row(laterId, 'Later', 5000, '2026-01-03T00:00:00Z'),
          ]));

      final result = await repo.fetchProductsByIds([laterId]);
      final products = (result as Success<List<Product>>).value;

      expect(products.single.name, 'Later');
      expect(repo.findProductById(laterId)?.name, 'Later');
      expect(
        repo.cacheForTest?.map((p) => p.id),
        contains('11111111-1111-1111-1111-111111111111'),
      );
    });
  });
}
