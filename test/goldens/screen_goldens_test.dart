// Golden baselines are generated on Linux CI (.github/workflows/goldens.yml).
// No Windows-rendered PNG is committed as truth. `dart_test.yaml` skips
// this tag by default so a plain `flutter test` stays platform-independent.
@Tags(['golden'])
library;

import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../integration_test/support/fakes.dart';
import '../helpers/memory_storefront_persistence.dart';

typedef _Seed = void Function(MemoryStorefrontPersistence persistence);

({String name, String route, Object? extra, bool auth, bool admin, _Seed? seed})
    _screen(
  String name,
  String route, {
  Object? extra,
  bool auth = false,
  bool admin = false,
  _Seed? seed,
}) =>
        (
          name: name,
          route: route,
          extra: extra,
          auth: auth,
          admin: admin,
          seed: seed,
        );

void _seedCart(MemoryStorefrontPersistence persistence) {
  persistence.cartLines = [
    {
      'productId': 'p-1',
      'color': 'Emerald',
      'length': '2m',
      'quantity': 2,
    },
  ];
}

void main() {
  final screens = [
    _screen('home', Routes.home),
    _screen('catalog', Routes.catalog),
    _screen('product_details', '/product/p-1'),
    _screen('cart', Routes.cart, seed: _seedCart),
    _screen('checkout', Routes.checkout, auth: true, seed: _seedCart),
    _screen('orders', Routes.orders, auth: true),
    _screen('order_success', Routes.orderSuccess, auth: true, extra: 'ORD-NEW'),
    _screen('settings', Routes.settings),
    _screen('admin_dashboard', Routes.admin, admin: true),
  ];

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final themeMode in ['light', 'dark']) {
      for (final screen in screens) {
        testWidgets(
          'golden ${screen.name} ${locale.languageCode} $themeMode',
          (tester) async {
            final persistence = MemoryStorefrontPersistence();
            screen.seed?.call(persistence);
            await pumpRealApp(
              tester,
              locale: locale,
              themeMode: themeMode,
              persistence: persistence,
              orders: FakeOrdersRepository.seededOrders,
              isAdmin: screen.admin,
            );
            if (screen.auth || screen.admin) {
              await signInThroughUi(tester,
                  arabic: locale.languageCode == 'ar');
            }

            final context = tester.element(find.byType(Navigator).first);
            GoRouter.of(context).go(screen.route, extra: screen.extra);
            await tester.pumpAndSettle();

            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile(
                '${screen.name}_${locale.languageCode}_$themeMode.png',
              ),
            );
          },
        );
      }
    }
  }
}
