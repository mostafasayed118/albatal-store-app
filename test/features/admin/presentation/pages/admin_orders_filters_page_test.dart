import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_orders_filter_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/services/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

class _SilentShareService implements ShareService {
  @override
  Future<void> shareText(String message) async {}

  @override
  Future<void> shareFile({
    required String fileName,
    required String content,
    required String mimeType,
  }) async {}
}

AdminOrder _order({
  required String id,
  required AdminOrderStatus status,
  required DateTime placedAt,
  String? method,
  String? customer,
}) =>
    AdminOrder(
      id: id,
      status: status,
      total: const Money.egp(100),
      placedAt: placedAt,
      paymentMethod: method,
      customerName: customer,
    );

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  setUpAll(() {
    registerFallbackValue(AdminOrderStatus.placed);
  });

  final now = DateTime.now();
  final noonToday = DateTime(now.year, now.month, now.day, 12);
  final queue = [
    _order(
      id: 'ORD-1',
      status: AdminOrderStatus.placed,
      placedAt: noonToday,
      method: 'cod',
      customer: 'Ahmed Mansour',
    ),
    _order(
      id: 'ORD-2',
      status: AdminOrderStatus.shipped,
      placedAt: noonToday.subtract(const Duration(days: 3)),
      method: 'instapay',
      customer: 'Laila El-Sayed',
    ),
    _order(
      id: 'ORD-3',
      status: AdminOrderStatus.delivered,
      placedAt: noonToday.subtract(const Duration(days: 40)),
      method: 'paymob_card',
      customer: 'Nour Hassan',
    ),
  ];

  Widget harness() => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<AdminCubit>(
              create: (_) => AdminCubit(repo, access: repo, customers: repo),
            ),
            BlocProvider<AdminOrdersFilterCubit>(
              create: (_) => AdminOrdersFilterCubit(),
            ),
          ],
          child: AdminOrdersPage(shareService: _SilentShareService()),
        ),
      );

  Future<void> pumpLoaded(WidgetTester tester) async {
    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success(queue));
    await tester.pumpWidget(harness());
    await tester.pump();
    await tester.pump();
  }

  testWidgets('search narrows the visible queue', (tester) async {
    await pumpLoaded(tester);
    expect(find.text('#ORD-1...'), findsOneWidget);
    expect(find.text('#ORD-2...'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('adminOrderSearch')), 'laila');
    await tester.pump();

    expect(find.text('#ORD-2...'), findsOneWidget);
    expect(find.text('#ORD-1...'), findsNothing);
  });

  testWidgets('payment menu is built from the loaded methods', (tester) async {
    await pumpLoaded(tester);

    await tester.tap(find.byKey(const ValueKey('adminOrderPaymentFilter')));
    await tester.pumpAndSettle();

    expect(find.text('Cash on Delivery'), findsOneWidget);
    expect(find.text('InstaPay'), findsOneWidget);
    expect(find.text('Credit Card'), findsOneWidget);

    await tester.tap(find.text('InstaPay').last);
    await tester.pumpAndSettle();

    expect(find.text('#ORD-2...'), findsOneWidget);
    expect(find.text('#ORD-1...'), findsNothing);
    expect(find.text('Payment: InstaPay'), findsOneWidget);
  });

  testWidgets('date menu narrows to today', (tester) async {
    await pumpLoaded(tester);

    await tester.tap(find.byKey(const ValueKey('adminOrderDateFilter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();

    expect(find.text('#ORD-1...'), findsOneWidget);
    expect(find.text('#ORD-2...'), findsNothing);
    expect(find.text('Date: Today'), findsOneWidget);
  });

  testWidgets('desktop KPI strip counts the queue and excludes dead money',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success([
              queue[0],
              queue[1],
              queue[2],
              // Cancelled money must not read as revenue.
              _order(
                id: 'ORD-4',
                status: AdminOrderStatus.cancelled,
                placedAt: noonToday,
                method: 'cod',
                customer: 'Cancelled Order',
              ),
            ]));
    await tester.pumpWidget(harness());
    await tester.pump();
    await tester.pump();

    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Awaiting payment'), findsOneWidget);
    expect(find.text('Revenue'), findsOneWidget);
    // Three non-cancelled orders at 100 EGP each.
    expect(find.text('300 EGP'), findsOneWidget);
  });

  testWidgets('the search field keeps its query across a reload',
      (tester) async {
    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success(queue));
    final cubit = AdminCubit(repo, access: repo, customers: repo);
    final filters = AdminOrdersFilterCubit();
    await cubit.loadOrders();

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider<AdminCubit>.value(value: cubit),
          BlocProvider<AdminOrdersFilterCubit>.value(value: filters),
        ],
        child: AdminOrdersPage(shareService: _SilentShareService()),
      ),
    ));
    await tester.pump();

    await tester.enterText(
        find.byKey(const ValueKey('adminOrderSearch')), 'laila');
    await tester.pump();

    // The app-bar status filter reloads the queue; the bar is rebuilt from
    // the loading state while the cubit keeps the query.
    await cubit.loadOrders();
    await tester.pump();
    await tester.pump();

    expect(find.text('laila'), findsOneWidget);
    expect(find.text('#ORD-2...'), findsOneWidget);
    expect(find.text('#ORD-1...'), findsNothing);
  });

  testWidgets('All Orders clears an active status filter', (tester) async {
    await pumpLoaded(tester);

    await tester.tap(find.byKey(const ValueKey('adminOrderStatusFilter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delivered').last);
    await tester.pumpAndSettle();
    verify(() => repo.getAllOrders(status: AdminOrderStatus.delivered))
        .called(1);

    await tester.tap(find.byKey(const ValueKey('adminOrderStatusFilter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Orders').last);
    await tester.pumpAndSettle();

    // Initial load took one null-status call; clearing the filter must add
    // a second. `>= 1` would already pass before the menu is touched.
    verify(() => repo.getAllOrders(status: null)).called(2);
  });

  testWidgets('filters that hide everything say No results found',
      (tester) async {
    await pumpLoaded(tester);

    await tester.enterText(
        find.byKey(const ValueKey('adminOrderSearch')), 'zzz');
    await tester.pump();

    expect(find.text('No results found'), findsOneWidget);
    expect(find.text('No orders found'), findsNothing);
  });

  testWidgets('empty queue still offers the filters', (tester) async {
    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => const Success([]));
    await tester.pumpWidget(harness());
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('adminOrderSearch')), findsOneWidget);
    expect(find.text('No orders found'), findsOneWidget);
  });
}
