import 'dart:async';

import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/data/admin_orders_store.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_orders_port.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _FakeRpc extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpc();

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic value) onValue, {
    Function? onError,
  }) =>
      Future.value(null).then(onValue, onError: onError);
}

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  test('shipping with carrier writes tracking before the status transition',
      () async {
    final client = _MockClient();
    when(() => client.rpc('admin_set_order_tracking',
        params: any(named: 'params'))).thenAnswer((_) => _FakeRpc());
    when(() => client.rpc('update_order_status', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc());
    final AdminOrdersPort store = SupabaseAdminOrders(client: client);

    final result = await store.updateOrderStatus(
      'o1',
      AdminOrderStatus.shipped,
      trackingNumber: 'AWB-123',
      carrier: 'Aramex',
    );

    expect(result, isA<Success<void>>());
    verifyInOrder([
      () => client.rpc('admin_set_order_tracking', params: {
            'p_order_id': 'o1',
            'p_carrier': 'Aramex',
            'p_tracking_number': 'AWB-123',
          }),
      () => client.rpc('update_order_status', params: {
            'p_order_id': 'o1',
            'p_new_status': 'shipped',
            'p_tracking_number': 'AWB-123',
          }),
    ]);
  });

  test('a carrier-only write still calls the tracking RPC', () async {
    final client = _MockClient();
    when(() => client.rpc('admin_set_order_tracking',
        params: any(named: 'params'))).thenAnswer((_) => _FakeRpc());
    when(() => client.rpc('update_order_status', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc());
    final AdminOrdersPort store = SupabaseAdminOrders(client: client);

    final result = await store.updateOrderStatus(
      'o1',
      AdminOrderStatus.processing,
      carrier: 'Aramex',
    );

    expect(result, isA<Success<void>>());
    verify(() => client.rpc('admin_set_order_tracking', params: {
          'p_order_id': 'o1',
          'p_carrier': 'Aramex',
          'p_tracking_number': null,
        })).called(1);
  });

  test('a status-only transition does not call the tracking RPC', () async {
    final client = _MockClient();
    when(() => client.rpc('update_order_status', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc());
    final AdminOrdersPort store = SupabaseAdminOrders(client: client);

    await store.updateOrderStatus('o1', AdminOrderStatus.processing);

    verifyNever(() =>
        client.rpc('admin_set_order_tracking', params: any(named: 'params')));
  });
}
