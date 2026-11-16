import 'package:al_batal_elite/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/profile_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/cart_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/order_success_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/responsive_scaffold.dart';
import 'package:al_batal_elite/shared/components/responsive_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/memory_storefront_persistence.dart';
import '../../helpers/responsive_probes.dart';
import '../../helpers/stub_auth_repositories.dart';

Widget _pageApp(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

BlocProvider<AuthCubit> _authProvider(Widget child) => BlocProvider<AuthCubit>(
      create: (_) => AuthCubit(
        authRepository: StubAuthRepository(),
        profileRepository: StubProfileRepository(),
      )..checkSession(),
      child: child,
    );

final _capped = find.byWidgetPredicate(
  (widget) => widget is ResponsiveShell || widget is ResponsiveScaffold,
);

void main() {
  testWidgets('cart is width-capped on a tablet', (tester) async {
    setProbeSurface(tester, ProbeSurface.tabletLandscape);
    await tester.pumpWidget(_pageApp(BlocProvider<CartCubit>(
      create: (_) => CartCubit(MemoryStorefrontPersistence()),
      child: const CartPage(),
    )));
    await tester.pumpAndSettle();

    expect(_capped, findsWidgets);
  });

  testWidgets('profile is width-capped on a tablet', (tester) async {
    setProbeSurface(tester, ProbeSurface.tabletLandscape);
    await tester.pumpWidget(_pageApp(_authProvider(const ProfilePage())));
    await tester.pumpAndSettle();

    expect(_capped, findsWidgets);
  });

  testWidgets('forgot password is width-capped on a tablet', (tester) async {
    setProbeSurface(tester, ProbeSurface.tabletLandscape);
    await tester
        .pumpWidget(_pageApp(_authProvider(const ForgotPasswordPage())));
    await tester.pumpAndSettle();

    expect(_capped, findsWidgets);
  });

  testWidgets('order success is width-capped on a tablet', (tester) async {
    setProbeSurface(tester, ProbeSurface.tabletLandscape);
    await tester.pumpWidget(_pageApp(
      const OrderSuccessPage(orderId: 'ORD-123'),
    ));
    await tester.pumpAndSettle();

    expect(_capped, findsWidgets);
  });
}
