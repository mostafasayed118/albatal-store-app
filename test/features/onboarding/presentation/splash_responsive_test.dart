import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/onboarding/domain/repositories/onboarding_repository.dart';
import 'package:al_batal_elite/features/onboarding/presentation/cubit/onboarding_cubit.dart';
import 'package:al_batal_elite/features/onboarding/presentation/pages/splash_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/brand_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

final class _Onboarding implements OnboardingRepository {
  @override
  Future<Result<bool>> hasCompleted() async => const Success(true);

  @override
  Future<Result<void>> complete() async => const Success(null);
}

Future<GoRouter> _pumpSplash(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final cubit = OnboardingCubit(_Onboarding());
  addTearDown(cubit.close);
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
  return router;
}

/// Flushes the splash animation + delayed navigation so no timer or
/// ticker outlives the test (the destination replaces the splash).
Future<void> _flush(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('logo keeps its 240dp design size on a tall phone',
      (tester) async {
    await _pumpSplash(tester, const Size(400, 800));
    final pending = tester.takeException();

    final logo = tester.widget<BrandLogo>(find.byType(BrandLogo));
    expect(logo.height, 240);
    await _flush(tester);
    expect(pending, isNull);
  });

  testWidgets('logo shrinks instead of overflowing on a short screen',
      (tester) async {
    await _pumpSplash(tester, const Size(640, 240));
    final pending = tester.takeException();

    final logo = tester.widget<BrandLogo>(find.byType(BrandLogo));
    expect(logo.height, lessThan(240));
    await _flush(tester);
    expect(pending, isNull);
  });

  testWidgets('no overflow at 2.0 text scale on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final cubit = OnboardingCubit(_Onboarding());
    addTearDown(cubit.close);
    final router = GoRouter(
      initialLocation: '/splash',
      routes: [
        GoRoute(
          path: '/splash',
          builder: (_, __) => BlocProvider.value(
            value: cubit,
            child: const MediaQuery(
              data: MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(2.0),
              ),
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
    final pending = tester.takeException();

    final logo = tester.widget<BrandLogo>(find.byType(BrandLogo));
    expect(logo.height, lessThan(240));
    await _flush(tester);
    expect(pending, isNull);
  });
}
