import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/order_invoice_loader_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/reorder_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/customer_invoice_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/orders_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _product = Product(
  id: 'p1',
  name: 'Royal Linen',
  category: 'Linen',
  price: Money.egp(100),
  imageColor: 0xFF176B57,
);

Order _order(String id, OrderStatus status) => Order(
      id: id,
      items: [
        const CartItem(
            product: _product, color: 'Emerald', length: '2m', quantity: 1)
      ],
      subtotal: const Money.egp(100),
      shipping: Money.zero,
      total: const Money.egp(100),
      status: status,
      placedAt: DateTime.utc(2026, 11, 20),
      paymentMethod: 'card',
    );

final class _Repo implements OrdersRepository {
  const _Repo(this.orders);
  final List<Order> orders;

  @override
  Future<Result<List<Order>>> readOrders() async => Success(orders);

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    for (final order in orders) {
      if (order.id == orderId) return Success(order);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async => const Success(null);
}

final class _NoCatalog implements CatalogRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _harness(List<Order> orders) {
  final cubit = OrdersCubit(_Repo(orders));
  final reorder = ReorderCubit(
    catalog: _NoCatalog(),
    addToCart: (_, {color = '', length = '', quantity = 1}) {},
  );
  return MultiBlocProvider(
    providers: [
      BlocProvider.value(value: cubit),
      BlocProvider.value(value: reorder),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: OrdersPage(),
    ),
  );
}

void main() {
  testWidgets('filter pills render All, Processing, Shipped, Delivered',
      (tester) async {
    await tester.pumpWidget(_harness(const []));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('orderFilterPills')), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Processing'), findsOneWidget);
    expect(find.text('Shipped'), findsOneWidget);
    expect(find.text('Delivered'), findsOneWidget);
  });

  testWidgets('tapping a pill filters the list and All restores it',
      (tester) async {
    final orders = [
      _order('A', OrderStatus.processing),
      _order('B', OrderStatus.shipped),
    ];
    await tester.pumpWidget(_harness(orders));
    await tester.pumpAndSettle();

    expect(find.text('#A'), findsOneWidget);
    expect(find.text('#B'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('orderPill_processing')));
    await tester.pumpAndSettle();

    expect(find.text('#A'), findsOneWidget);
    expect(find.text('#B'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('orderPill_all')));
    await tester.pumpAndSettle();

    expect(find.text('#A'), findsOneWidget);
    expect(find.text('#B'), findsOneWidget);
  });

  testWidgets('card tracker renders and actions are Track then Reorder',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness([_order('A', OrderStatus.processing)]));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('orderTracker_A')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderTrack_A')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderReorder_A')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderInvoice_A')), findsOneWidget);
    expect(find.text('Invoice'), findsOneWidget);

    final track = tester.getTopLeft(find.byKey(const ValueKey('orderTrack_A')));
    final reorder =
        tester.getTopLeft(find.byKey(const ValueKey('orderReorder_A')));
    final invoice =
        tester.getTopLeft(find.byKey(const ValueKey('orderInvoice_A')));
    expect(track.dx, lessThan(reorder.dx));
    expect(reorder.dx, lessThan(invoice.dx));
  });

  testWidgets('Track Order expands the read-only timeline', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_harness([_order('A', OrderStatus.processing)]));
    await tester.pumpAndSettle();

    expect(find.text('Order tracking'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('orderTrack_A')));
    await tester.pumpAndSettle();
    expect(find.text('Order tracking'), findsOneWidget);
  });

  testWidgets('cancel works from Active and Completed tabs', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final l = AppLocalizationsEn();
    await tester.pumpWidget(_harness([
      _order('A', OrderStatus.placed),
      _order('B', OrderStatus.paid),
    ]));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.cancelOrder).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.cancelOrderConfirmAction));
    await tester.pumpAndSettle();
    expect(find.text(l.cancelOrderSuccess), findsOneWidget);

    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.cancelOrder).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.cancelOrderConfirmAction));
    await tester.pumpAndSettle();
    expect(find.text(l.cancelOrderSuccess), findsOneWidget);
  });

  testWidgets('Invoice action opens the customer invoice route',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final order = _order('A', OrderStatus.processing);
    final allOrders = [
      order,
      _order('B', OrderStatus.paid),
      _order('C', OrderStatus.cancelled),
    ];
    final ordersCubit = OrdersCubit(_Repo(allOrders));
    final reorder = ReorderCubit(
      catalog: _NoCatalog(),
      addToCart: (_, {color = '', length = '', quantity = 1}) {},
    );
    addTearDown(ordersCubit.close);
    addTearDown(reorder.close);
    final router = GoRouter(
      initialLocation: '/orders',
      routes: [
        GoRoute(path: '/orders', builder: (_, __) => const OrdersPage()),
        GoRoute(
          // P2-24: id in the path; the loader page resolves by order id.
          path: Routes.orderInvoiceDetail,
          builder: (_, s) => BlocProvider(
            key: ValueKey('order-invoice-${s.pathParameters['id']!}'),
            create: (_) => OrderInvoiceLoaderCubit(_Repo(allOrders))
              ..load(s.pathParameters['id']!),
            child: const OrderInvoiceLoaderPage(),
          ),
        ),
      ],
    );

    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: ordersCubit),
        BlocProvider.value(value: reorder),
      ],
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('orderInvoice_A')));
    await tester.pumpAndSettle();
    expect(find.text('#A'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('orderInvoice_B')));
    await tester.pumpAndSettle();
    expect(find.text('#B'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelled'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('orderInvoice_C')));
    await tester.pumpAndSettle();
    expect(find.text('#C'), findsOneWidget);
  });
}
