import 'dart:async';

import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/data/supabase_orders_repository.dart';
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

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  test('ok response is a success', () async {
    final client = _MockClient();
    when(() => client.rpc('cancel_order', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc({'ok': true, 'code': 'cancelled'}));
    final repo = SupabaseOrdersRepository(client: client);

    final result = await repo.cancelOrder('o1');
    expect(result, isA<Success<void>>());
  });

  test('not_cancellable maps to the localized-not-cancellable code', () async {
    final client = _MockClient();
    when(() => client.rpc('cancel_order', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc({'ok': false, 'code': 'not_cancellable'}));
    final repo = SupabaseOrdersRepository(client: client);

    final result = await repo.cancelOrder('o1');
    final error = (result as Failure).error;
    expect(error.code, 'order_not_cancellable');
  });

  test('order_not_found maps to the shared not-found code', () async {
    final client = _MockClient();
    when(() => client.rpc('cancel_order', params: any(named: 'params')))
        .thenAnswer((_) => _FakeRpc({'ok': false, 'code': 'order_not_found'}));
    final repo = SupabaseOrdersRepository(client: client);

    final result = await repo.cancelOrder('o1');
    expect((result as Failure).error.code, 'not_found');
  });

  test('not_authenticated maps to the shared session code', () async {
    final client = _MockClient();
    when(() => client.rpc('cancel_order', params: any(named: 'params')))
        .thenAnswer(
            (_) => _FakeRpc({'ok': false, 'code': 'not_authenticated'}));
    final repo = SupabaseOrdersRepository(client: client);

    final result = await repo.cancelOrder('o1');
    expect((result as Failure).error.code, 'not_authenticated');
  });

  test('transport failure becomes order_cancel_failed', () async {
    final client = _MockClient();
    when(() => client.rpc('cancel_order', params: any(named: 'params')))
        .thenThrow(Exception('offline'));
    final repo = SupabaseOrdersRepository(client: client);

    final result = await repo.cancelOrder('o1');
    expect((result as Failure).error.code, 'order_cancel_failed');
  });
}
