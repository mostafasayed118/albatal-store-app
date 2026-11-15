import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/reorder_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/order_card.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoCatalog implements CatalogRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Order _order({
  OrderStatus status = OrderStatus.pending,
  String? carrier,
  String? tracking,
}) =>
    Order(
      id: 'o1',
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: status,
      placedAt: DateTime.utc(2026, 1, 1),
      paymentMethod: 'cod',
      carrier: carrier,
      trackingNumber: tracking,
    );

Widget _harness(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BlocProvider(
        create: (_) => ReorderCubit(
          catalog: _NoCatalog(),
          addToCart: (_, {color = '', length = '', quantity = 1}) {},
        ),
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets(
      'pending order shows Cancel and confirms before calling the server',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(_harness(OrderCard(
      order: _order(),
      isCompleted: false,
      scheme: AppTheme.light().colorScheme,
      onCancel: (_) async {
        calls++;
        return const Success(null);
      },
    )));
    await tester.tap(find.text('#o1'));
    await tester.pumpAndSettle();

    expect(find.text('Cancel Order'), findsOneWidget);
    await tester.tap(find.text('Cancel Order'));
    await tester.pumpAndSettle();

    expect(find.text('Cancel this order?'), findsOneWidget);
    expect(calls, 0);
    await tester.tap(find.text('Yes, cancel order'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('Order cancelled'), findsOneWidget);
  });

  testWidgets('a failed cancellation shows the localized failure',
      (tester) async {
    await tester.pumpWidget(_harness(OrderCard(
      order: _order(),
      isCompleted: false,
      scheme: AppTheme.light().colorScheme,
      onCancel: (_) async =>
          const Failure(AppError('nope', code: 'order_cancel_failed')),
    )));
    await tester.tap(find.text('#o1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, cancel order'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not cancel this order. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('dismissing the confirmation dialog does not cancel',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(_harness(OrderCard(
      order: _order(),
      isCompleted: false,
      scheme: AppTheme.light().colorScheme,
      onCancel: (_) async {
        calls++;
        return const Success(null);
      },
    )));
    await tester.tap(find.text('#o1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel Order'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.text('Cancel this order?'), findsNothing);
  });

  testWidgets('shipped order hides Cancel', (tester) async {
    await tester.pumpWidget(_harness(OrderCard(
      order: _order(status: OrderStatus.shipped),
      isCompleted: false,
      scheme: AppTheme.light().colorScheme,
      onCancel: (_) async => const Success(null),
    )));
    await tester.tap(find.text('#o1'));
    await tester.pumpAndSettle();

    expect(find.text('Cancel Order'), findsNothing);
  });

  testWidgets('tracking and carrier render and copy confirms', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            SystemChannels.platform, (call) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await tester.pumpWidget(_harness(OrderCard(
      order: _order(
        status: OrderStatus.shipped,
        carrier: 'Aramex',
        tracking: 'AWB-123',
      ),
      isCompleted: false,
      scheme: AppTheme.light().colorScheme,
    )));
    await tester.tap(find.text('#o1'));
    await tester.pumpAndSettle();

    expect(find.text('Carrier: Aramex'), findsOneWidget);
    expect(find.text('Tracking Number: AWB-123'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Copy'));
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tracking number copied'), findsOneWidget);
  });
}
