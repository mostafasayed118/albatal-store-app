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
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/checkout_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/shared/components/stitch/stitch_primary_cta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/memory_storefront_persistence.dart';

const _addr = Address(
  id: 'addr-1',
  recipient: 'Ahmed Mansour',
  line: '12 El Tahrir St',
  city: 'Cairo',
  country: 'Egypt',
);

final class _AddrRepo implements AddressRepository {
  const _AddrRepo(this.addresses);
  final List<Address> addresses;

  @override
  Future<Result<List<Address>>> read() async => Success(addresses);

  @override
  Future<Result<void>> save(List<Address> addresses) async =>
      const Success(null);
}

final class _CheckoutRepo implements CheckoutRepository {
  const _CheckoutRepo();

  @override
  Future<Result<PendingOrder>> placeOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required Address? address,
    String? couponCode,
    String? idempotencyKey,
  }) async {
    final subtotal = items.fold(
        Money.zero, (Money v, CartItem i) => v + i.product.price * i.quantity);
    return Success(PendingOrder(
      orderId: 'ORD-STUB-1',
      subtotal: subtotal,
      shipping: const Money.egp(75),
      total: subtotal + const Money.egp(75),
      expiresAt: DateTime(2030),
    ));
  }
}

Widget _harness({required bool withAddress, Key? key}) {
  final store = MemoryStorefrontPersistence();
  final cart = CartCubit(store)
    ..add(products.first, color: 'Emerald', length: '2m', quantity: 1);
  return MaterialApp(
    key: key,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: cart),
        BlocProvider(create: (_) => WishlistCubit(store)),
        BlocProvider(create: (_) => OrdersCubit(store)),
        BlocProvider(
          create: (_) =>
              AddressesCubit(_AddrRepo(withAddress ? const [_addr] : const [])),
        ),
      ],
      child: const CheckoutPage(checkoutRepository: _CheckoutRepo()),
    ),
  );
}

void main() {
  testWidgets('step labels read Address, Payment, Summary', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(withAddress: true));
    await tester.pumpAndSettle();

    expect(find.text('Address'), findsWidgets);
    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Summary'), findsWidgets);
  });

  testWidgets('selected address renders as a keyed selected card',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        _harness(withAddress: true, key: const ValueKey('with-address')));
    await tester.pump();
    await tester
        .element(find.byType(CheckoutPage))
        .read<AddressesCubit>()
        .load();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('checkoutSelectedAddressCard')),
        findsOneWidget);
    expect(find.text('Ahmed Mansour'), findsWidgets);

    await tester.pumpWidget(
        _harness(withAddress: false, key: const ValueKey('without-address')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('checkoutSelectedAddressCard')),
        findsNothing);
  });

  testWidgets('checkout CTA is the Stitch gradient CTA', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(withAddress: true));
    await tester.pumpAndSettle();

    expect(find.byType(StitchPrimaryCta), findsOneWidget);
  });

  testWidgets('policy-based delivery estimate renders without a fake date',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness(withAddress: false));
    await tester.pumpAndSettle();

    expect(find.text('Estimated delivery'), findsOneWidget);
    expect(find.text('1-3 business days after dispatch'), findsOneWidget);
    expect(find.textContaining('2026'), findsNothing);
  });

  test('Arabic step label getters exist', () {
    final ar = AppLocalizationsAr();
    expect(ar.checkoutStepAddress, 'العنوان');
    expect(ar.checkoutStepSummary, 'الملخص');
    expect(ar.estimatedDelivery, 'التوصيل المتوقع');
    expect(ar.estimatedDeliveryWindow, isNotEmpty);
  });
}
