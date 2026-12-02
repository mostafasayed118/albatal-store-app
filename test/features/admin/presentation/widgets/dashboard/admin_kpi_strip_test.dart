import 'package:al_batal_elite/features/admin/presentation/widgets/dashboard/admin_kpi_strip.dart';
import 'package:al_batal_elite/features/admin/presentation/widgets/dashboard/admin_stat_card.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

const _items = [
  AdminKpi(
    label: 'Orders',
    value: '12',
    icon: Icons.receipt_long,
    color: Colors.green,
  ),
  AdminKpi(
    label: 'Awaiting payment',
    value: '3',
    icon: Icons.pending_actions,
    color: Colors.orange,
  ),
  AdminKpi(
    label: 'Revenue',
    value: '300 EGP',
    icon: Icons.payments_outlined,
    color: Colors.blue,
  ),
];

void main() {
  testWidgets('renders one card per KPI with its label and value',
      (tester) async {
    _size(tester, const Size(1000, 800));
    await tester.pumpWidget(_app(const AdminKpiStrip(items: _items)));

    expect(find.byType(AdminStatCard), findsNWidgets(3));
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Awaiting payment'), findsOneWidget);
    expect(find.text('300 EGP'), findsOneWidget);
  });

  testWidgets('lays three across on desktop and one on a phone',
      (tester) async {
    _size(tester, const Size(1000, 800));
    await tester.pumpWidget(_app(const AdminKpiStrip(items: _items)));
    final wide = tester.getSize(find.byType(AdminStatCard).first).width;
    expect(wide, greaterThan(300));

    _size(tester, const Size(500, 800));
    await tester.pumpWidget(_app(const AdminKpiStrip(items: _items)));
    final narrow = tester.getSize(find.byType(AdminStatCard).first).width;
    expect(narrow, greaterThan(480));
  });

  testWidgets('an empty strip renders nothing', (tester) async {
    await tester.pumpWidget(_app(const AdminKpiStrip(items: [])));
    expect(find.byType(AdminStatCard), findsNothing);
  });
}
