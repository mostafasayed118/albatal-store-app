import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_cart_repository.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_cart_sync_remote.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/auth_session_port.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(String id) => Product(
      id: id,
      name: 'Product $id',
      category: 'fabric',
      price: const Money.egp(100),
      imageColor: 0,
    );

CartItem _item(String id, {int quantity = 1}) => CartItem(
    product: _product(id), color: 'Emerald', length: '2m', quantity: quantity);

class _FakeLocal implements CartRepository, CartBatchHydration {
  _FakeLocal([List<CartItem>? seed]) : items = [...?seed];

  List<CartItem> items;
  var failReads = false;
  var failWrites = false;
  var writeCalls = 0;

  @override
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId) async =>
      failReads
          ? const Failure(AppError('nope', code: kFailureLoad))
          : Success([...items]);

  @override
  Future<Result<List<CartItem>>> readCartBatched(
    ProductLookup productForId, {
    ProductBatchLookup? productsForIds,
  }) =>
      readCart(productForId);

  @override
  Future<Result<void>> writeCart(List<CartItem> items) async {
    writeCalls++;
    if (failWrites) {
      return const Failure(AppError('nope', code: kFailureSave));
    }
    this.items = [...items];
    return const Success(null);
  }
}

class _FakeRemote implements CartSyncRemote {
  _FakeRemote([List<CartSyncLine>? seed]) : server = [...?seed];

  List<CartSyncLine> server;
  var fail = false;
  var pulls = 0;
  var pushes = 0;
  List<CartSyncLine>? lastPushed;

  @override
  Future<List<CartSyncLine>> pullCart() async {
    pulls++;
    if (fail) throw Exception('network down');
    return [...server];
  }

  @override
  Future<void> pushCart(List<CartSyncLine> lines) async {
    pushes++;
    lastPushed = [...lines];
    if (fail) throw Exception('network down');
    server = [...lines];
  }
}

class _FakeSession implements AuthSessionPort {
  _FakeSession(this.email);

  final String? email;

  @override
  String? currentUserEmail() => email;
}

Future<Product?> Function(String) _lookup(Map<String, Product> catalog) =>
    (id) async => catalog[id];

/// Cart cloud sync (migration 095): local-first decorator.
void main() {
  group('parseCartLines', () {
    test('decodes valid rows and drops malformed ones', () {
      final lines = parseCartLines([
        {
          'product_id': 'p1',
          'color': 'Emerald',
          'length': '2m',
          'quantity': 2,
          'sample': false,
        },
        {'product_id': '', 'quantity': 1},
        {'product_id': 'p2', 'quantity': 0},
        {'product_id': 'p3', 'quantity': 100},
        {'product_id': 'p4', 'quantity': '2'},
        'garbage',
        null,
      ]);
      expect(lines, [
        const CartSyncLine(
            productId: 'p1', color: 'Emerald', length: '2m', quantity: 2),
      ]);
    });

    test('non-list shape is ignored', () {
      expect(parseCartLines(null), isEmpty);
      expect(parseCartLines({'rows': []}), isEmpty);
    });
  });

  group('guest (signed out)', () {
    test('read and write stay local with zero remote calls', () async {
      final local = _FakeLocal([_item('p1')]);
      final remote = _FakeRemote();
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession(null),
      );
      final catalog = {'p1': _product('p1')};

      final read = await repo.readCart(_lookup(catalog));
      final write = await repo.writeCart([_item('p2')]);

      expect(read, isA<Success<List<CartItem>>>());
      expect((read as Success<List<CartItem>>).value.single.product.id, 'p1');
      expect(write, isA<Success<void>>());
      expect(remote.pulls, 0);
      expect(remote.pushes, 0);
      expect(local.items.single.product.id, 'p2');
    });
  });

  group('signed in', () {
    test('empty server cart is seeded from the local one', () async {
      final local = _FakeLocal([_item('p1', quantity: 2)]);
      final remote = _FakeRemote();
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      await repo.readCart(_lookup({'p1': _product('p1')}));

      expect(remote.pushes, 1);
      expect(remote.server.single.productId, 'p1');
      expect(remote.server.single.quantity, 2);
    });

    test('non-empty server cart wins per line and is persisted', () async {
      final local = _FakeLocal([_item('p1', quantity: 1)]);
      final remote = _FakeRemote([
        const CartSyncLine(
            productId: 'p1', color: 'Emerald', length: '2m', quantity: 3),
        const CartSyncLine(
            productId: 'p2', color: 'Gold', length: '1m', quantity: 1),
      ]);
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      final result = await repo
          .readCart(_lookup({'p1': _product('p1'), 'p2': _product('p2')}));

      final items = (result as Success<List<CartItem>>).value;
      expect(
          items.map((i) => (i.product.id, i.quantity)), [('p1', 3), ('p2', 1)]);
      expect(local.items.length, 2);
      expect(remote.lastPushed?.length, 2);
    });

    test('remote read failure falls back to the local cart', () async {
      final local = _FakeLocal([_item('p1')]);
      final remote = _FakeRemote()..fail = true;
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      final result = await repo.readCart(_lookup({'p1': _product('p1')}));

      expect((result as Success<List<CartItem>>).value.single.product.id, 'p1');
    });

    test('write pushes; a remote failure returns sync-pending but keeps local',
        () async {
      final local = _FakeLocal();
      final remote = _FakeRemote();
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      expect(await repo.writeCart([_item('p1')]), isA<Success<void>>());
      expect(remote.server.single.productId, 'p1');

      remote.fail = true;
      final failed = await repo.writeCart([_item('p2')]);

      expect(failed, isA<Failure<void>>());
      expect((failed as Failure<void>).error.code, kFailureSave);
      expect(local.items.single.product.id, 'p2');
    });

    test('batched read resolves remote-only lines through the batch lookup',
        () async {
      final local = _FakeLocal();
      final remote = _FakeRemote([
        const CartSyncLine(
            productId: 'p9', color: 'Ivory', length: '5m', quantity: 1),
      ]);
      final repo = SupabaseCartRepository(
        local: local,
        remote: remote,
        session: _FakeSession('customer@example.com'),
      );

      final result = await repo.readCartBatched(
        _lookup(const {}),
        productsForIds: (ids) async => [for (final id in ids) _product(id)],
      );

      expect((result as Success<List<CartItem>>).value.single.product.id, 'p9');
    });
  });
}
