import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/order_success_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/l10n/money_copy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/memory_storefront_persistence.dart';

Widget _harness(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );

Order _fixture() {
  const product = Product(
    id: 'silk-01',
    name: 'Royal Emerald Silk',
    category: 'Silk',
    price: Money.egp(1290),
    imageColor: 0xFF176B57,
  );
  return Order(
    id: 'ord-1',
    items: [
      const CartItem(
          product: product, color: 'Emerald', length: '2m', quantity: 2)
    ],
    subtotal: const Money.egp(2580),
    shipping: const Money.egp(75),
    total: const Money.egp(2655),
    status: OrderStatus.paid,
    placedAt: DateTime(2026, 11, 29),
    paymentMethod: 'Card',
    address: const Address(
      id: 'addr-1',
      recipient: 'Ahmed Mansour',
      line: '12 El Tahrir St',
      city: 'Cairo',
      country: 'Egypt',
    ),
    carrier: 'Express',
    trackingNumber: 'TRK-1',
  );
}

void main() {
  testWidgets('four order blocks render from the fixture order data',
      (tester) async {
    final order = _fixture();
    await tester.pumpWidget(_harness(OrderSuccessPage(
      orderId: order.id,
      order: order,
    )));
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();

    // Delivery block.
    expect(find.text(l.shipping), findsNWidgets(2));
    expect(find.text('Express'), findsOneWidget);
    expect(find.text('TRK-1'), findsOneWidget);

    // Address block.
    expect(find.text(l.shippingTo), findsOneWidget);
    expect(find.text('12 El Tahrir St, Cairo, Egypt'), findsOneWidget);

    // Summary block: values come from the order object only.
    expect(find.text(l.orderSummary), findsOneWidget);
    expect(find.text(moneyText(l, order.subtotal)), findsOneWidget);
    expect(find.text(moneyText(l, order.shipping)), findsWidgets);
    expect(find.text(moneyText(l, order.total)), findsOneWidget);

    // Payment-method block.
    expect(find.text(l.paymentMethod), findsOneWidget);
    expect(find.text('Card'), findsOneWidget);

    // Existing actions are still present.
    expect(find.text(l.trackMyOrder), findsOneWidget);
    expect(find.text(l.continueShopping), findsOneWidget);
  });

  testWidgets('blocks are omitted when no order object is available',
      (tester) async {
    await tester.pumpWidget(_harness(const OrderSuccessPage(orderId: 'ord-1')));
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    expect(find.text(l.orderSummary), findsNothing);
    expect(find.text(l.trackMyOrder), findsOneWidget);
    expect(find.text(l.continueShopping), findsOneWidget);
  });

  testWidgets('order is resolved from the app-scoped order book by id',
      (tester) async {
    final order = _fixture();
    final cubit = OrdersCubit(MemoryStorefrontPersistence());
    (cubit as dynamic)
        .emit(OrdersState(orders: [order], status: OrdersStatus.ready));
    addTearDown(cubit.close);

    await tester.pumpWidget(BlocProvider.value(
      value: cubit,
      child: _harness(const OrderSuccessPage(orderId: 'ord-1')),
    ));
    await tester.pumpAndSettle();

    expect(find.text(AppLocalizationsEn().orderSummary), findsOneWidget);
  });

  testWidgets('missing address and payment method stay honest', (tester) async {
    final order = _fixture();
    final sparse = Order(
      id: order.id,
      items: order.items,
      subtotal: order.subtotal,
      shipping: order.shipping,
      total: order.total,
      status: order.status,
      placedAt: order.placedAt,
      paymentMethod: '',
    );
    await tester.pumpWidget(
        _harness(OrderSuccessPage(orderId: sparse.id, order: sparse)));
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    expect(find.text(l.noAddressProvided), findsOneWidget);
    expect(find.text(l.paymentMethodUnknown), findsOneWidget);
  });

  test('Arabic order copy getters resolve', () {
    final ar = AppLocalizationsAr();
    expect(ar.carrier, isNotEmpty);
    expect(ar.cancelOrderConfirmTitle, isNotEmpty);
    expect(ar.security, isNotEmpty);
    expect(ar.authenticComoLoom, isNotEmpty);
  });
}
