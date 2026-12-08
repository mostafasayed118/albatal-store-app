import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_orders_filter_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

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

  /// Loads [orders] into the queue cubit and returns it with a fresh filter
  /// cubit over that queue.
  Future<({AdminCubit orders, AdminOrdersFilterCubit filters})> loaded(
      List<AdminOrder> orders) async {
    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success(orders));
    final cubit = AdminCubit(repo, access: repo, customers: repo);
    await cubit.loadOrders();
    return (orders: cubit, filters: AdminOrdersFilterCubit());
  }

  final now = DateTime.now();
  final noonToday = DateTime(now.year, now.month, now.day, 12);
  final threeDaysAgo = noonToday.subtract(const Duration(days: 3));
  final twentyDaysAgo = noonToday.subtract(const Duration(days: 20));
  final fortyDaysAgo = noonToday.subtract(const Duration(days: 40));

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
      placedAt: threeDaysAgo,
      method: 'instapay',
      customer: 'Laila El-Sayed',
    ),
    _order(
      id: 'ORD-3',
      status: AdminOrderStatus.delivered,
      placedAt: twentyDaysAgo,
      method: 'cod',
      customer: 'Mostafa Adel',
    ),
    _order(
      id: 'ORD-4',
      status: AdminOrderStatus.delivered,
      placedAt: fortyDaysAgo,
      method: 'paymob_card',
      customer: 'Nour Hassan',
    ),
  ];

  test('payment filter narrows the queue and the menu uses real values',
      () async {
    final (:orders, :filters) = await loaded(queue);
    expect(filters.state.paymentMethodsFor(orders.state.orders),
        ['cod', 'instapay', 'paymob_card']);

    filters.setPaymentFilter('cod');
    expect(filters.state.applyTo(orders.state.orders).map((o) => o.id),
        ['ORD-1', 'ORD-3']);

    filters.setPaymentFilter(null);
    expect(filters.state.applyTo(orders.state.orders), hasLength(4));
  });

  test('date windows are day-based, not 24h-based', () async {
    final (:orders, :filters) = await loaded(queue);

    filters.setDateRange(AdminOrderDateRange.today);
    expect(
        filters.state.applyTo(orders.state.orders).map((o) => o.id), ['ORD-1']);

    filters.setDateRange(AdminOrderDateRange.last7Days);
    expect(filters.state.applyTo(orders.state.orders).map((o) => o.id),
        ['ORD-1', 'ORD-2']);

    filters.setDateRange(AdminOrderDateRange.last30Days);
    expect(
      filters.state.applyTo(orders.state.orders).map((o) => o.id),
      ['ORD-1', 'ORD-2', 'ORD-3'],
    );

    filters.setDateRange(AdminOrderDateRange.all);
    expect(filters.state.applyTo(orders.state.orders), hasLength(4));
  });

  test('search matches order id and customer name, case-insensitively',
      () async {
    final (:orders, :filters) = await loaded(queue);

    filters.setOrderSearch('ord-4');
    expect(filters.state.applyTo(orders.state.orders).single.id, 'ORD-4');

    filters.setOrderSearch('LAILA');
    expect(filters.state.applyTo(orders.state.orders).single.id, 'ORD-2');

    filters.setOrderSearch('  ');
    expect(filters.state.applyTo(orders.state.orders), hasLength(4));
  });

  test('status, payment and date filters compose', () async {
    final (:orders, :filters) = await loaded(queue);

    filters.setStatusFilter(AdminOrderStatus.delivered);
    await orders.loadOrders(status: AdminOrderStatus.delivered);
    filters.setPaymentFilter('cod');
    filters.setDateRange(AdminOrderDateRange.last30Days);

    // ORD-3 is delivered + cod + inside 30 days. ORD-4 fails payment and
    // date; ORD-1/2 fail status.
    expect(filters.state.applyTo(orders.state.orders).single.id, 'ORD-3');
  });

  test('filters survive a reload and apply to the new queue', () async {
    final (:orders, :filters) = await loaded(queue);
    filters.setPaymentFilter('instapay');

    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success([queue[1]]));
    await orders.loadOrders();

    expect(filters.state.applyTo(orders.state.orders).single.id, 'ORD-2');

    when(() => repo.getAllOrders(status: any(named: 'status')))
        .thenAnswer((_) async => Success([queue[0]]));
    await orders.loadOrders();
    expect(filters.state.applyTo(orders.state.orders), isEmpty);
  });

  test('card and paymob_card are one method, not two labels', () async {
    final (:orders, :filters) = await loaded([
      _order(
        id: 'pre-070',
        status: AdminOrderStatus.placed,
        placedAt: noonToday,
        method: 'card',
        customer: 'Old Card Row',
      ),
      _order(
        id: 'post-070',
        status: AdminOrderStatus.placed,
        placedAt: noonToday,
        method: 'paymob_card',
        customer: 'New Card Row',
      ),
      _order(
        id: 'cod',
        status: AdminOrderStatus.placed,
        placedAt: noonToday,
        method: 'cod',
        customer: 'COD Row',
      ),
    ]);

    expect(filters.state.paymentMethodsFor(orders.state.orders),
        ['cod', 'paymob_card']);

    filters.setPaymentFilter('paymob_card');
    expect(filters.state.applyTo(orders.state.orders).map((o) => o.id),
        ['pre-070', 'post-070']);
  });

  test('setters ignore redundant values', () async {
    final (:orders, :filters) = await loaded(queue);
    final before = filters.state;

    filters.setOrderSearch('');
    filters.setPaymentFilter(null);
    filters.setDateRange(AdminOrderDateRange.all);

    expect(filters.state, same(before));
  });
}
