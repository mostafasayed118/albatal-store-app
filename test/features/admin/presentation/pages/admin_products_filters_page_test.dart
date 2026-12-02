import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_products_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_products_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/services/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

class _RecordingShareService implements ShareService {
  final List<({String fileName, String content, String mimeType})> files = [];

  @override
  Future<void> shareText(String message) async {}

  @override
  Future<void> shareFile({
    required String fileName,
    required String content,
    required String mimeType,
  }) async =>
      files.add((fileName: fileName, content: content, mimeType: mimeType));
}

AdminProduct _product({
  required String id,
  required String name,
  required String slug,
  required int priceMinor,
  required bool active,
}) =>
    AdminProduct(
      id: id,
      name: name,
      slug: slug,
      categoryId: 'cat',
      categoryName: 'Silk',
      basePrice: Money(priceMinor),
      isActive: active,
    );

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  final products = [
    _product(
        id: 'p1',
        name: 'Emerald Silk',
        slug: 'emerald-silk',
        priceMinor: 90000,
        active: true),
    _product(
        id: 'p2',
        name: 'Navy Velvet',
        slug: 'navy-velvet',
        priceMinor: 45000,
        active: false),
    _product(
        id: 'p3',
        name: 'Ivory Cotton',
        slug: 'ivory-cotton',
        priceMinor: 60000,
        active: true),
  ];

  Future<void> pumpPage(WidgetTester tester,
      {ShareService? shareService}) async {
    when(() => repo.getAllProducts())
        .thenAnswer((_) async => Success(products));
    tester.view.physicalSize = const Size(1080, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AdminProductsPage(repository: repo, shareService: shareService),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('search narrows the product list', (tester) async {
    await pumpPage(tester);
    expect(find.text('Emerald Silk'), findsOneWidget);
    expect(find.text('Navy Velvet'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('adminProductSearch')), 'velvet');
    await tester.pumpAndSettle();

    expect(find.text('Navy Velvet'), findsOneWidget);
    expect(find.text('Emerald Silk'), findsNothing);
  });

  testWidgets('status menu switches between published and draft',
      (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('adminProductStatusFilter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Published').last);
    await tester.pumpAndSettle();

    expect(find.text('Emerald Silk'), findsOneWidget);
    expect(find.text('Ivory Cotton'), findsOneWidget);
    expect(find.text('Navy Velvet'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('adminProductStatusFilter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draft').last);
    await tester.pumpAndSettle();

    expect(find.text('Navy Velvet'), findsOneWidget);
    expect(find.text('Emerald Silk'), findsNothing);
  });

  testWidgets('sort menu reorders the visible rows', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('adminProductSort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price: low to high').last);
    await tester.pumpAndSettle();

    final titles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title! as Text).data)
        .toList();
    expect(titles, ['Navy Velvet', 'Ivory Cotton', 'Emerald Silk']);
  });

  testWidgets('desktop KPI strip splits published from draft', (tester) async {
    await pumpPage(tester);

    expect(find.text('Published'), findsOneWidget);
    expect(find.text('Draft'), findsOneWidget);
    // AppBar title + KPI label.
    expect(find.text('Products'), findsNWidgets(2));
  });

  testWidgets('export shares only the rows the filters leave visible',
      (tester) async {
    final share = _RecordingShareService();
    await pumpPage(tester, shareService: share);

    await tester.enterText(
        find.byKey(const ValueKey('adminProductSearch')), 'velvet');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Export products as CSV'));
    await tester.pump();

    expect(share.files, hasLength(1));
    final file = share.files.single;
    expect(file.mimeType, 'text/csv');
    expect(file.fileName, startsWith('products-'));
    expect(file.content, contains('Navy Velvet'));
    expect(file.content, isNot(contains('Emerald Silk')));
  });

  testWidgets('the search field keeps its query across a reload',
      (tester) async {
    when(() => repo.getAllProducts())
        .thenAnswer((_) async => Success(products));
    final cubit = AdminProductsCubit(repository: repo);
    await cubit.load();

    tester.view.physicalSize = const Size(1080, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AdminProductsPage(repository: repo, cubit: cubit),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const ValueKey('adminProductSearch')), 'velvet');
    await tester.pumpAndSettle();

    await cubit.load();
    await tester.pumpAndSettle();

    expect(find.text('velvet'), findsOneWidget);
    expect(find.text('Navy Velvet'), findsOneWidget);
    expect(find.text('Emerald Silk'), findsNothing);
  });

  testWidgets('a filter that hides everything shows No results found',
      (tester) async {
    await pumpPage(tester);

    await tester.enterText(
        find.byKey(const ValueKey('adminProductSearch')), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No results found'), findsOneWidget);
  });
}
