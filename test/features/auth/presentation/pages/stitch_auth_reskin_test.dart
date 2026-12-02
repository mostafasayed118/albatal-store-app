import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/auth/domain/entities/auth_outcome.dart';
import 'package:al_batal_elite/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/reset_password_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_in_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_up_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/auth_page_fakes.dart';

AuthCubit _cubit(AuthPageFakeAuthRepository auth) => AuthCubit(
      authRepository: auth,
      profileRepository: const AuthPageFakeProfileRepository(),
    );

Widget _app({
  required AuthCubit cubit,
  required String initialLocation,
  required Widget page,
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: initialLocation,
        builder: (_, __) => BlocProvider.value(value: cubit, child: page),
      ),
      GoRoute(
        path: Routes.signIn,
        builder: (_, __) => const Scaffold(body: Text('SIGN_IN')),
      ),
      GoRoute(
        path: Routes.signUp,
        builder: (_, __) => const Scaffold(body: Text('SIGN_UP')),
      ),
      GoRoute(
        path: Routes.forgotPassword,
        builder: (_, __) => const Scaffold(body: Text('FORGOT')),
      ),
      GoRoute(
        path: Routes.home,
        builder: (_, __) => const Scaffold(body: Text('HOME')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: router,
  );
}

Future<void> _pump(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  group('Stitch auth reskin (06–09)', () {
    testWidgets(
        '06 Sign In uses the Stitch gold CTA, OR divider and '
        'leading field icons', (tester) async {
      final auth = AuthPageFakeAuthRepository()
        ..signInResult = const Success(Authenticated('u'));
      final cubit = _cubit(auth);
      addTearDown(cubit.close);
      await cubit.checkSession();
      await _pump(
          tester,
          _app(
            cubit: cubit,
            initialLocation: Routes.signIn,
            page: const SignInPage(),
          ));

      expect(find.byKey(const ValueKey('stitchPrimaryCta')), findsOneWidget);
      expect(find.text('OR'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.byIcon(Icons.mail_outline), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    });

    testWidgets('07 Sign Up shows the Stitch subtitle and leading icons',
        (tester) async {
      final cubit = _cubit(AuthPageFakeAuthRepository());
      addTearDown(cubit.close);
      await cubit.checkSession();
      await _pump(
          tester,
          _app(
            cubit: cubit,
            initialLocation: Routes.signUp,
            page: const SignUpPage(),
          ));

      expect(
        find.text('Join the premier destination for high-end textiles'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
      expect(find.byKey(const ValueKey('stitchPrimaryCta')), findsOneWidget);
    });

    testWidgets(
        '08 Forgot Password shows the Stitch recovery header and '
        'back link', (tester) async {
      final cubit = _cubit(AuthPageFakeAuthRepository());
      addTearDown(cubit.close);
      await cubit.checkSession();
      await _pump(
          tester,
          _app(
            cubit: cubit,
            initialLocation: Routes.forgotPassword,
            page: const ForgotPasswordPage(),
          ));

      expect(find.text('Account Recovery'), findsOneWidget);
      expect(find.text('Back to Sign In'), findsOneWidget);
      expect(find.byKey(const ValueKey('stitchPrimaryCta')), findsOneWidget);
    });

    testWidgets(
        '09 Reset Password shows the Stitch security header and '
        'strength row', (tester) async {
      final cubit = _cubit(AuthPageFakeAuthRepository());
      addTearDown(cubit.close);
      await cubit.checkSession();
      await _pump(
          tester,
          _app(
            cubit: cubit,
            initialLocation: '/reset-password',
            page: const ResetPasswordPage(),
          ));

      expect(find.text('Security'), findsOneWidget);
      expect(find.text('Strength:'), findsOneWidget);
      expect(find.text('Strong'), findsOneWidget);
      expect(find.byKey(const ValueKey('stitchPrimaryCta')), findsOneWidget);
    });
  });
}
