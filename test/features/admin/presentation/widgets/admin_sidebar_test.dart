import 'package:al_batal_elite/features/admin/presentation/widgets/admin_shell.dart';
import 'package:al_batal_elite/features/admin/presentation/widgets/admin_sidebar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _routes = [
  '/admin',
  '/admin/sales',
  '/admin/orders',
  '/admin/instapay',
  '/admin/inventory',
  '/admin/catalog',
  '/admin/products',
  '/admin/categories',
  '/admin/coupons',
  '/admin/wholesale-prices',
  '/admin/customers',
  '/admin/reviews',
];

Widget _app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  test('isSelected keeps the section on its child routes', () {
    expect(AdminSidebar.isSelected('/admin', '/admin'), isTrue);
    // The dashboard path must never prefix-match the whole admin area.
    expect(AdminSidebar.isSelected('/admin/orders', '/admin'), isFalse);
    expect(AdminSidebar.isSelected('/admin/orders', '/admin/orders'), isTrue);
    expect(
      AdminSidebar.isSelected('/admin/orders/o-1', '/admin/orders'),
      isTrue,
    );
    expect(
      AdminSidebar.isSelected('/admin/products/new', '/admin/products'),
      isTrue,
    );
    // Sibling paths that share a prefix must not light up.
    expect(AdminSidebar.isSelected('/admin/categories', '/admin/catalog'),
        isFalse);
    expect(
        AdminSidebar.isSelected('/admin/customers', '/admin/coupons'), isFalse);
  });

  testWidgets('desktop shell renders every destination and marks the section',
      (tester) async {
    _desktop(tester);
    await tester.pumpWidget(_app(
      const AdminShell(location: '/admin/orders', child: Text('page')),
    ));

    expect(find.byType(AdminSidebar), findsOneWidget);
    for (final route in _routes) {
      expect(find.byKey(ValueKey('adminNav_$route')), findsOneWidget,
          reason: '$route missing from the rail');
    }
    expect(find.text('Al Batal Elite'), findsOneWidget);
    expect(find.text('Admin Suite'), findsOneWidget);

    final orders = tester
        .widget<ListTile>(find.byKey(const ValueKey('adminNav_/admin/orders')));
    expect(orders.selected, isTrue);
    final sales = tester
        .widget<ListTile>(find.byKey(const ValueKey('adminNav_/admin/sales')));
    expect(sales.selected, isFalse);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('narrow layouts keep the plain child without a rail',
      (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(
      const AdminShell(location: '/admin/orders', child: Text('page')),
    ));

    expect(find.byType(AdminSidebar), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('tapping a destination reports its route once', (tester) async {
    _desktop(tester);
    final tapped = <String>[];
    await tester.pumpWidget(_app(Scaffold(
      body: AdminSidebar(
        location: '/admin',
        onNavigate: tapped.add,
      ),
    )));

    await tester.tap(find.byKey(const ValueKey('adminNav_/admin/customers')));
    await tester.pump();
    expect(tapped, ['/admin/customers']);

    // The active section is inert: no redundant navigation.
    await tester.tap(find.byKey(const ValueKey('adminNav_/admin')));
    await tester.pump();
    expect(tapped, ['/admin/customers']);
  });

  testWidgets('a section highlighted by a child route still navigates',
      (tester) async {
    _desktop(tester);
    final tapped = <String>[];
    await tester.pumpWidget(_app(Scaffold(
      body: AdminSidebar(
        location: '/admin/products/new',
        onNavigate: tapped.add,
      ),
    )));

    final products = find.byKey(const ValueKey('adminNav_/admin/products'));
    expect(tester.widget<ListTile>(products).selected, isTrue);
    await tester.tap(products);
    await tester.pump();

    // P1 review finding: the highlighted tile must return to its own list
    // instead of swallowing the tap on child routes.
    expect(tapped, ['/admin/products']);
  });

  testWidgets('Arabic locale renders the rail right-to-left', (tester) async {
    _desktop(tester);
    await tester.pumpWidget(_app(
      const AdminShell(location: '/admin', child: SizedBox.shrink()),
      locale: const Locale('ar'),
    ));

    expect(find.text('لوحة التحكم'), findsOneWidget);
    expect(find.text('إدارة المتجر'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(AdminSidebar))),
      TextDirection.rtl,
    );
  });
}
