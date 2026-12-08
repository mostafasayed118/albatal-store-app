import 'package:al_batal_elite/features/storefront/data/synced_back_in_stock_alert_store.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/auth_session_port.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/restock_subscription_remote.dart';
import 'package:al_batal_elite/shared/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLocal implements BackInStockAlertStore {
  _FakeLocal([Set<String>? seed]) : ids = {...?seed};

  Set<String> ids;

  @override
  Set<String> get watchedProductIds => {...ids};

  @override
  bool isWatched(String productId) => ids.contains(productId);

  @override
  void setWatched(String productId, bool enabled) {
    enabled ? ids.add(productId) : ids.remove(productId);
  }
}

class _FakeRemote implements RestockSubscriptionRemote {
  final Set<String> server = {};
  final List<String> events = [];
  var fail = false;

  @override
  Future<Set<String>> readSubscriptions() async => {...server};

  @override
  Future<void> subscribe(Set<String> productIds) async {
    final sorted = productIds.toList()..sort();
    events.add('subscribe:${sorted.join(',')}');
    if (fail) throw Exception('network down');
    server.addAll(productIds);
  }

  @override
  Future<void> unsubscribe(Set<String> productIds) async {
    final sorted = productIds.toList()..sort();
    events.add('unsubscribe:${sorted.join(',')}');
    if (fail) throw Exception('network down');
    server.removeAll(productIds);
  }
}

class _FakeSession implements AuthSessionPort {
  _FakeSession(this.email);

  final String? email;

  @override
  String? currentUserEmail() => email;
}

/// Back-in-stock sync (migration 094): local-first decorator.
void main() {
  test('guest toggle stays local and never touches the remote', () async {
    final local = _FakeLocal();
    final remote = _FakeRemote();
    final store = SyncedBackInStockAlertStore(
      local: local,
      remote: remote,
      session: _FakeSession(null),
    );

    store.setWatched('p1', true);
    await Future<void>.delayed(Duration.zero);

    expect(local.ids, {'p1'});
    expect(remote.events, isEmpty);
  });

  test('signed-in toggle on subscribes and off unsubscribes', () async {
    final local = _FakeLocal();
    final remote = _FakeRemote();
    final store = SyncedBackInStockAlertStore(
      local: local,
      remote: remote,
      session: _FakeSession('customer@example.com'),
    );

    store.setWatched('p1', true);
    await Future<void>.delayed(Duration.zero);
    expect(remote.events, ['subscribe:p1']);
    expect(remote.server, {'p1'});

    store.setWatched('p1', false);
    await Future<void>.delayed(Duration.zero);
    expect(remote.events, ['subscribe:p1', 'unsubscribe:p1']);
    expect(remote.server, isEmpty);
    expect(local.ids, isEmpty);
  });

  test('signed-in read pushes the local watched ids', () async {
    final local = _FakeLocal({'p1', 'p2'});
    final remote = _FakeRemote();
    final store = SyncedBackInStockAlertStore(
      local: local,
      remote: remote,
      session: _FakeSession('customer@example.com'),
    );

    await store.syncFromLocal();

    expect(remote.events, ['subscribe:p1,p2']);
    expect(remote.server, {'p1', 'p2'});
  });

  test('guest read does not push', () async {
    final remote = _FakeRemote();
    final store = SyncedBackInStockAlertStore(
      local: _FakeLocal({'p1'}),
      remote: remote,
      session: _FakeSession(null),
    );

    await store.syncFromLocal();

    expect(remote.events, isEmpty);
  });

  test('remote failure keeps the local toggle and never throws', () async {
    final local = _FakeLocal();
    final remote = _FakeRemote()..fail = true;
    final store = SyncedBackInStockAlertStore(
      local: local,
      remote: remote,
      session: _FakeSession('customer@example.com'),
    );

    store.setWatched('p1', true);
    await Future<void>.delayed(Duration.zero);
    await store.syncFromLocal();

    expect(local.ids, {'p1'});
    expect(store.isWatched('p1'), isTrue);
  });
}
