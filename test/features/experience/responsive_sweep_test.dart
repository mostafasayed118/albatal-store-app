import 'package:al_batal_elite/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/profile_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_in_page.dart';
import 'package:al_batal_elite/features/auth/presentation/pages/sign_up_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/order_success_page.dart';
import 'package:al_batal_elite/shared/components/app_button.dart';
import 'package:al_batal_elite/shared/components/responsive_scaffold.dart';
import 'package:al_batal_elite/shared/components/responsive_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/experience_harnesses.dart';
import '../../helpers/responsive_probes.dart';

class _Screen {
  const _Screen(this.name, this.build, this.action);

  final String name;
  final Widget Function(Locale? locale, double scale) build;
  final Finder Function() action;
}

final _screens = <_Screen>[
  _Screen('cart', (l, s) => experienceCartApp(locale: l, textScale: s),
      () => find.byType(AppButton).first),
  _Screen(
      'profile',
      (l, s) => experienceAuthApp(const ProfilePage(), locale: l, textScale: s),
      () => find.byType(FilledButton).first),
  _Screen(
      'sign in',
      (l, s) => experienceAuthApp(const SignInPage(), locale: l, textScale: s),
      () => find.byType(FilledButton).first),
  _Screen(
      'sign up',
      (l, s) => experienceAuthApp(const SignUpPage(), locale: l, textScale: s),
      () => find.byType(FilledButton).first),
  _Screen(
      'forgot password',
      (l, s) => experienceAuthApp(const ForgotPasswordPage(),
          locale: l, textScale: s),
      () => find.byType(FilledButton).first),
  _Screen(
      'order success',
      (l, s) => experienceApp(const OrderSuccessPage(orderId: 'ORD-1'),
          locale: l, textScale: s),
      () => find.byType(AppButton).first),
  _Screen('checkout', (l, s) => experienceCheckoutApp(locale: l, textScale: s),
      () => find.byType(FilledButton).first),
  _Screen('orders', (l, s) => experienceOrdersApp(locale: l, textScale: s),
      () => find.byType(TabBar).first),
];

final _capped = find.byWidgetPredicate(
  (widget) => widget is ResponsiveShell || widget is ResponsiveScaffold,
);

void main() {
  for (final surface in ProbeSurface.values) {
    for (final screen in _screens) {
      testWidgets(
          '${screen.name} at ${surface.label}: no overflow, capped, '
          'action reachable', (tester) async {
        setProbeSurface(tester, surface);
        await tester.pumpWidget(screen.build(null, 1.0));
        await tester.pumpAndSettle();

        expectNoOverflowException(tester);
        expect(_capped, findsWidgets,
            reason: '${screen.name} must use the shared responsive cap');
        await expectActionReachable(tester, screen.action());
        expectTapTargetsAtLeast48(tester, find.byType(IconButton));
      });
    }
  }

  for (final locale in const [Locale('en'), Locale('ar')]) {
    for (final screen in _screens) {
      testWidgets(
          '${screen.name} at 2.0 text scale (${locale.languageCode}): '
          'no overflow and action reachable', (tester) async {
        setProbeSurface(tester, ProbeSurface.phonePortrait);
        await tester.pumpWidget(screen.build(locale, 2.0));
        await tester.pumpAndSettle();

        expectNoOverflowException(tester);
        await expectActionReachable(tester, screen.action());
      });
    }
  }
}
