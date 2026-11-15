import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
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
}
