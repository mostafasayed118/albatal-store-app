import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/storefront/data/checkout_service.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/pending_order.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/checkout_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'checkout_service_test.dart'
    show MockSupabaseClient, FakePostgrestFilterBuilder;

Product _cutFabric() => const Product(
      id: 'fabric-01',
      name: 'Cut Silk',
      category: 'Silk',
      price: Money(12000),
      imageColor: 0xFF064E3B,
      sellByLength: true,
      minCutMeters: 1.0,
    );

Map<String, dynamic> _rpcResponse() => {
      'order_id': 'server-ord-002',
      'subtotal': 100,
      'shipping': 0,
      'total': 100,
      'expires_at': '2026-09-14T00:00:00Z',
      'status': 'pending',
    };

Future<Map<String, dynamic>> _capture(List<CartItem> items) async {
  final client = MockSupabaseClient();
  when(() => client.rpc('create_checkout_order', params: any(named: 'params')))
      .thenAnswer((_) => FakePostgrestFilterBuilder<dynamic>(_rpcResponse()));
  final service = CheckoutService(client: client);
  await service.placeOrder(
    items: items,
    paymentMethod: PaymentMethod.paymobCard,
    address: null,
  );
  final captured = verify(() => client.rpc('create_checkout_order',
      params: captureAny(named: 'params'))).captured;
  return (captured.single as Map).cast<String, dynamic>();
}

/// Swatch-kit payload contract (migration 077 live): cut-length meters +
/// client-estimated totals and the sample flag ride `p_items` so the
/// server prices samples and cross-checks metered lines. The client
/// gate only fails closed for line types the server cannot price —
/// both flags are on, so every line below reaches the RPC.
void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  test('metered lines reach the RPC with the metered payload', () async {
    // 12000 minor/m x 12.5 m at the 5 % tier: tiered/m = 11400,
    // line_total = (12000*95*125+500)/1000 = 142500.
    final params = await _capture([
      CartItem(product: _cutFabric(), color: 'Emerald', length: '12.5'),
    ]);
    final line = (params['p_items'] as List).single as Map;
    expect(line['meters'], 12.5);
    expect(line['line_total'], 142500);
    expect(line['tiered_price'], 11400);
  });

  test('metered estimates mirror the server flash selection (AUD-002)',
      () async {
    // 12000 minor/m, flash 20%, tier 5%, 12.5 m: displayed/m =
    // 12000*80*95/10000 = 9120; line = 12000*80*95*125/100000 = 114000.
    final client = MockSupabaseClient();
    when(() =>
            client.rpc('create_checkout_order', params: any(named: 'params')))
        .thenAnswer((_) => FakePostgrestFilterBuilder<dynamic>(_rpcResponse()));
    final service = CheckoutService(
      client: client,
      flashSalesFetcher: () async => const [
        FlashSale(productId: 'fabric-01', discountPct: 20),
      ],
    );
    await service.placeOrder(
      items: [
        CartItem(product: _cutFabric(), color: 'Emerald', length: '12.5')
      ],
      paymentMethod: PaymentMethod.paymobCard,
      address: null,
    );
    final captured = verify(() => client.rpc('create_checkout_order',
        params: captureAny(named: 'params'))).captured;
    final params = (captured.single as Map).cast<String, dynamic>();
    final line = (params['p_items'] as List).single as Map;
    expect(line['line_total'], 114000);
    expect(line['tiered_price'], 9120);
  });

  test('sub-tier metered lines omit tiered_price', () async {
    // 5.0 m earns no tier: line_total = (12000*100*50+500)/1000 = 60000,
    // and the undiscounted per-meter price rides no tiered_price key.
    final params = await _capture([
      CartItem(product: _cutFabric(), color: 'Emerald', length: '5.0'),
    ]);
    final line = (params['p_items'] as List).single as Map;
    expect(line['meters'], 5.0);
    expect(line['line_total'], 60000);
    expect(line.containsKey('tiered_price'), isFalse);
  });

  test('sample lines reach the RPC flagged sample-only', () async {
    final params = await _capture([
      CartItem(
        product: _cutFabric(),
        color: 'Emerald',
        length: 'sample',
        sample: true,
      ),
    ]);
    final line = (params['p_items'] as List).single as Map;
    expect(line, {
      'product_id': 'fabric-01',
      'size': 'sample',
      'color': 'Emerald',
      'quantity': 1,
      'sample': true,
    });
  });

  // Correction 4: a failed flash refresh must never silently submit
  // an estimate that can diverge from the charge.
  group('flash refresh failure (correction 4)', () {
    late MockSupabaseClient client;
    var failFetch = false;
    var fetchResult = const <FlashSale>[];
    // Counted in the stub itself: mocktail verify() CONSUMES matched
    // calls, so a second verify would undercount — the counter cannot.
    var rpcSubmitCount = 0;

    setUp(() {
      client = MockSupabaseClient();
      failFetch = false;
      fetchResult = const [];
      rpcSubmitCount = 0;
      when(() =>
              client.rpc('create_checkout_order', params: any(named: 'params')))
          .thenAnswer((_) {
        rpcSubmitCount++;
        return FakePostgrestFilterBuilder<dynamic>(_rpcResponse());
      });
    });

    CheckoutService serviceWithMutableFetcher() => CheckoutService(
          client: client,
          flashSalesFetcher: () async {
            if (failFetch) throw StateError('flash_sales_unavailable:X');
            return fetchResult;
          },
        );

    Future<Result<PendingOrder>> place(List<CartItem> items) =>
        serviceWithMutableFetcher().placeOrder(
          items: items,
          paymentMethod: PaymentMethod.paymobCard,
          address: null,
        );

    int rpcCalls() => rpcSubmitCount;

    List<CartItem> metered() =>
        [CartItem(product: _cutFabric(), color: 'Emerald', length: '12.5')];

    test('fetcher success without flash proceeds to the RPC', () async {
      final service = serviceWithMutableFetcher();
      final result = await service.placeOrder(
        items: metered(),
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(result, isA<Success<PendingOrder>>());
      expect(rpcCalls(), 1);
    });

    test('fetcher failure with UNKNOWN flash state stops before the RPC',
        () async {
      failFetch = true;
      final result = await place(metered());
      expect(result, isA<Failure<PendingOrder>>());
      expect((result as Failure<PendingOrder>).error.code,
          kCheckoutPriceRefreshFailed);
      expect(rpcCalls(), 0);
    });

    test('fetcher failure after a KNOWN flash hit stops before the RPC',
        () async {
      final service = serviceWithMutableFetcher();
      fetchResult = const [
        FlashSale(productId: 'fabric-01', discountPct: 20),
      ];
      final first = await service.placeOrder(
        items: metered(),
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(first, isA<Success<PendingOrder>>());
      expect(rpcCalls(), 1);

      failFetch = true;
      final second = await service.placeOrder(
        items: metered(),
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(second, isA<Failure<PendingOrder>>());
      expect((second as Failure<PendingOrder>).error.code,
          kCheckoutPriceRefreshFailed);
      expect(rpcCalls(), 1, reason: 'no second RPC call may be submitted');
    });

    test('fetcher failure with a PROVEN no-flash cart proceeds', () async {
      final service = serviceWithMutableFetcher();
      // Last successful fetch: a sale exists, but not for this product.
      fetchResult = const [
        FlashSale(productId: 'other-product', discountPct: 30),
      ];
      final first = await service.placeOrder(
        items: metered(),
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(first, isA<Success<PendingOrder>>());

      failFetch = true;
      final second = await service.placeOrder(
        items: metered(),
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(second, isA<Success<PendingOrder>>());
      expect(rpcCalls(), 2);
    });

    test('sample lines are never flash-affected, even for a flashed product',
        () async {
      final service = serviceWithMutableFetcher();
      fetchResult = const [
        FlashSale(productId: 'fabric-01', discountPct: 20),
      ];
      final sample = [
        CartItem(
            product: _cutFabric(),
            color: 'Emerald',
            length: '12.5',
            sample: true),
      ];
      final first = await service.placeOrder(
        items: sample,
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(first, isA<Success<PendingOrder>>());

      failFetch = true;
      final second = await service.placeOrder(
        items: sample,
        paymentMethod: PaymentMethod.paymobCard,
        address: null,
      );
      expect(second, isA<Success<PendingOrder>>());
      expect(rpcCalls(), 2);
    });
  });

  test('fixed-size lines keep the legacy payload shape untouched', () async {
    const fixed = Product(
      id: 'fixed-01',
      name: 'Fixed',
      category: 'Silk',
      price: Money(129000),
      imageColor: 0xFF176B57,
    );
    final params = await _capture([
      const CartItem(
          product: fixed, color: 'Emerald', length: '2m', quantity: 2),
    ]);
    final line = (params['p_items'] as List).single as Map;
    expect(line, {
      'product_id': 'fixed-01',
      'size': '2m',
      'color': 'Emerald',
      'quantity': 2,
    });
  });
}
