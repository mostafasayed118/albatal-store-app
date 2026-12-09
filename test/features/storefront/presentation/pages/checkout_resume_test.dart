import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_repository.dart';
import 'package:al_batal_elite/features/addresses/presentation/cubit/addresses_cubit.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/pending_order.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/checkout_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/checkout_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/checkout_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/payment_route_args.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/memory_storefront_persistence.dart';

const _testAddress = Address(
  id: 'addr-1',
  recipient: 'Ahmed Mansour',
  line: '12 El Tahrir St',
  city: 'Cairo',
  country: 'Egypt',
);

class _StubAddrRepo implements AddressRepository {
  @override
  Future<Result<List<Address>>> read() async => const Success([_testAddress]);

  @override
  Future<Result<void>> save(List<Address> addresses) async =>
      const Success(null);
}

class _StubCheckoutRepo implements CheckoutRepository {
  @override
  Future<Result<PendingOrder>> placeOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required Address? address,
    String? couponCode,
    String? idempotencyKey,
  }) async =>
      Success(PendingOrder(
        orderId: 'ORD-RESUME-1',
        subtotal: const Money.egp(100),
        shipping: const Money.egp(75),
        total: const Money.egp(175),
        expiresAt: DateTime(2026, 12, 31),
      ));
}

CheckoutCubit _placingCubit() {
  final cubit = CheckoutCubit(_StubCheckoutRepo());
  (cubit as dynamic).emit(const CheckoutState(
    status: CheckoutStatus.placing,
    pendingOrderId: 'ORD-RESUME-1',
    serverSubtotal: Money.egp(100),
    serverShipping: Money.egp(75),
    serverTotal: Money.egp(175),
    selectedAddress: _testAddress,
  ));
  return cubit;
}

Widget _harness(CheckoutCubit checkout) {
  final store = MemoryStorefrontPersistence();
  final cart = CartCubit(store)
    ..add(products.first, color: 'Emerald', length: '2m', quantity: 1);
  final router = GoRouter(
    initialLocation: '/checkout',
    routes: [
      GoRoute(
        path: '/checkout',
        builder: (_, __) => CheckoutPage(
          checkoutRepository: _StubCheckoutRepo(),
          checkoutCubit: checkout,
        ),
      ),
      GoRoute(
        path: '/payment-method',
        builder: (_, state) {
          final extra = state.extra as PaymentMethodArgs?;
          return Scaffold(body: Text('payment:${extra?.orderId}'));
        },
      ),
    ],
  );
  return MultiBlocProvider(
    providers: [
      BlocProvider.value(value: cart),
      BlocProvider(create: (_) => WishlistCubit(store)),
      BlocProvider(create: (_) => OrdersCubit(store)),
      BlocProvider(create: (_) => AddressesCubit(_StubAddrRepo())),
    ],
    child: MaterialApp.router(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets('a pending order offers Complete Payment and resumes with its id',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final cubit = _placingCubit();
    addTearDown(cubit.close);

    await tester.pumpWidget(_harness(cubit));
    await tester.pumpAndSettle();

    expect(find.text('Complete Payment'), findsOneWidget);
    expect(find.text('Proceed to Payment'), findsNothing);

    await tester.tap(find.text('Complete Payment'));
    await tester.pumpAndSettle();

    expect(find.text('payment:ORD-RESUME-1'), findsOneWidget);
  });
}
