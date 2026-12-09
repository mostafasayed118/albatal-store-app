import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/storefront/data/checkout_service.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/pending_order.dart';
import 'package:al_batal_elite/shared/services/remote_config_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockSupabaseClient extends Mock implements SupabaseClient {}

class FakePostgrestFilterBuilder<T> extends Fake
    implements PostgrestFilterBuilder<T> {
  FakePostgrestFilterBuilder(this._value);
  final T _value;

  @override
  Future<R> then<R>(FutureOr<R> Function(T value) onValue,
      {Function? onError}) {
    return Future.value(_value).then(onValue, onError: onError);
  }

  @override
  Future<T> catchError(Function onError, {bool Function(Object error)? test}) {
    return Future.value(_value).catchError(onError, test: test);
  }

  @override
  Future<T> whenComplete(FutureOr<void> Function() action) {
    return Future.value(_value).whenComplete(action);
  }
}

class _FakeFetcher implements RemoteConfigFetcher {
  _FakeFetcher(this.values);
  final Map<String, String> values;

  @override
  Future<Map<String, String>> fetch() async => values;
}

Future<RemoteConfigService> _config(Map<String, String> values) async {
  final service = RemoteConfigService(fetcher: _FakeFetcher(values));
  await service.refresh();
  return service;
}

Product _fabric() => const Product(
      id: 'p1',
      name: 'Silk Roll',
      category: 'Silk',
      price: Money(12000),
      imageColor: 0xFF064E3B,
      sellByLength: true,
      minCutMeters: 1.0,
    );

/// P1-18: the sample/metered checkout gates read the fetched
/// app_config capabilities, failing closed before any RPC when the
/// server disables a path. The unfetched fallback keeps the exact
/// pre-P1-18 behavior (proven by the existing checkout suites).
void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  test('fetched sample_checkout_enabled=false fails closed, no RPC', () async {
    final client = MockSupabaseClient();
    final service = CheckoutService(
      client: client,
      remoteConfig: await _config({'sample_checkout_enabled': 'false'}),
    );
    final sample = CartItem(
        product: _fabric(), color: 'Emerald', length: 'sample', sample: true);

    final result = await service.placeOrder(
      items: [sample],
      paymentMethod: PaymentMethod.cashOnDelivery,
      address: null,
    );

    expect(result, isA<Failure<PendingOrder>>());
    verifyNever(() =>
        client.rpc('create_checkout_order', params: any(named: 'params')));
  });

  test('fetched metered_checkout_enabled=false fails closed, no RPC', () async {
    final client = MockSupabaseClient();
    final service = CheckoutService(
      client: client,
      remoteConfig: await _config({'metered_checkout_enabled': 'false'}),
    );
    final metered =
        CartItem(product: _fabric(), color: 'Emerald', length: '12.5');

    final result = await service.placeOrder(
      items: [metered],
      paymentMethod: PaymentMethod.cashOnDelivery,
      address: null,
    );

    expect(result, isA<Failure<PendingOrder>>());
    verifyNever(() =>
        client.rpc('create_checkout_order', params: any(named: 'params')));
  });
}
