// Display-screenshot capture; uses the golden renderer but is NOT visual truth.
// Tagged `screenshot` (NOT `golden`) so the Goldens CI verify job never runs it.
// Regenerate locally with:
//   flutter test --tags screenshot --run-skipped --update-goldens test/media/screenshot_capture_test.dart
@Tags(['screenshot'])
library;

import 'dart:io';

import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../integration_test/support/fakes.dart';
import '../helpers/app_fonts.dart';

/// The widget-test engine has no system Arabic font, so the app theme's
/// `sans-serif` fallback renders tofu. Register the bundled Noto Arabic file
/// under that family name so RTL screenshots show real glyphs.
Future<void> _loadCaptureFonts() async {
  await loadAppFonts();
  await (FontLoader('sans-serif')
        ..addFont(rootBundle.load('assets/fonts/NotoSansArabic-Variable.ttf')))
      .load();
  // Material icons are bundled with the Flutter SDK, not this app. Load them
  // from FLUTTER_ROOT so nav icons are real glyphs in the captured renders.
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File(
        '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    }
  }
}

/// Phase 9 Task 3: real renders of the app widget tree.
///
/// The Windows desktop integration driver has no `takeScreenshot` implementation
/// and `RenderRepaintBoundary.toImage()` never completes headlessly, so renders
/// are captured with the SDK's golden-file renderer into docs/media/. These
/// files are portfolio screenshots, NOT golden baselines: they live outside
/// test/goldens/, are not referenced by any test assertion, and are never used
/// as visual truth by CI. No mocked or generated imagery is involved.
void main() {
  Future<void> capture(
    WidgetTester tester, {
    required String name,
    String route = Routes.home,
    Locale? locale,
    String? themeMode,
    bool isAdmin = false,
    bool signedIn = false,
    Size size = const Size(390, 844),
  }) async {
    await _loadCaptureFonts();
    await pumpRealApp(
      tester,
      locale: locale,
      themeMode: themeMode,
      isAdmin: isAdmin,
      viewSize: size,
    );
    if (signedIn) {
      await signInThroughUi(tester, arabic: locale?.languageCode == 'ar');
    }
    if (route != Routes.home) {
      final context = tester.element(find.byType(Navigator).first);
      GoRouter.of(context).go(route);
      await tester.pumpAndSettle();
    }

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/media/$name.png'),
    );
  }

  testWidgets('home_en_light',
      (tester) => capture(tester, name: 'home_en_light', themeMode: 'light'));
  testWidgets(
      'home_ar_dark',
      (tester) => capture(tester,
          name: 'home_ar_dark', locale: const Locale('ar'), themeMode: 'dark'));
  testWidgets(
      'catalog_en_light',
      (tester) => capture(tester,
          name: 'catalog_en_light', route: Routes.catalog, themeMode: 'light'));
  testWidgets(
      'cart_ar_dark',
      (tester) => capture(tester,
          name: 'cart_ar_dark',
          route: Routes.cart,
          locale: const Locale('ar'),
          themeMode: 'dark'));
  testWidgets(
      'settings_en_dark',
      (tester) => capture(tester,
          name: 'settings_en_dark', route: Routes.settings, themeMode: 'dark'));
  testWidgets(
      'orders_en_light',
      (tester) => capture(tester,
          name: 'orders_en_light',
          route: Routes.orders,
          signedIn: true,
          themeMode: 'light'));
  testWidgets(
      'admin_en_light',
      (tester) => capture(tester,
          name: 'admin_en_light',
          route: Routes.admin,
          signedIn: true,
          isAdmin: true,
          themeMode: 'light'));
  testWidgets(
      'home_ar_tablet',
      (tester) => capture(tester,
          name: 'home_ar_tablet',
          locale: const Locale('ar'),
          themeMode: 'light',
          size: const Size(900, 1200)));
}
