import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_in_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_up_page.dart';
import 'package:al_batal_elite/features/onboarding/domain/repositories/onboarding_repository.dart';
import 'package:al_batal_elite/features/onboarding/presentation/cubit/onboarding_cubit.dart';
import 'package:al_batal_elite/features/onboarding/presentation/pages/splash_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/image_gallery.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/experience_harnesses.dart';

class _Onboarding implements OnboardingRepository {
  @override
  Future<Result<bool>> hasCompleted() async => const Success(true);

  @override
  Future<Result<void>> complete() async => const Success(null);
}

const _product = Product(
  id: 'gallery-probe',
  name: 'Royal Emerald Silk',
  category: 'Silk',
  price: Money.egp(100),
  imageColor: 0xFF176B57,
  images: [
    'assets/brand/logo_mark_on_light.png',
    'assets/brand/logo_mark_on_dark.png'
  ],
);

void main() {
  testWidgets('reduce motion opens the app without the splash delay',
      (tester) async {
    final cubit = OnboardingCubit(_Onboarding());
    final router = GoRouter(
      initialLocation: '/splash',
      routes: [
        GoRoute(
          path: '/splash',
          builder: (_, __) => BlocProvider.value(
            value: cubit,
            child: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: SplashPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/home',
          builder: (_, __) => const Scaffold(body: Text('HOME')),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
  });

  testWidgets('the product gallery never auto-advances', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: ImageGallery(product: _product),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    final firstDot = find.byKey(const ValueKey('gallery_dot_0'));
    expect(firstDot, findsOneWidget);
    final container = tester.widget<Container>(firstDot);
    final decoration = container.decoration as BoxDecoration;
    final active =
        Theme.of(tester.element(find.byType(ImageGallery))).colorScheme.primary;
    expect(decoration.color, active);
  });

  testWidgets('icon-only controls and gallery images carry labels',
      (tester) async {
    for (final page in <Widget>[const SignInPage(), const SignUpPage()]) {
      await tester.pumpWidget(experienceAuthApp(page));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show or hide password'), findsOneWidget);
    }

    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ImageGallery(product: _product),
    ));
    await tester.pumpAndSettle();
    final semanticsHandle = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Product image viewer: Royal Emerald Silk'),
      findsWidgets,
    );
    semanticsHandle.dispose();
  });
}
