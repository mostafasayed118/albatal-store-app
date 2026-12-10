import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:al_batal_elite/shared/routing/auth_redirect.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('authRedirect guest policy (P2-34)', () {
    test('guests may open the wishlist (local-only until sign-in)', () {
      expect(
        authRedirect(
          isAuthenticated: false,
          isAdmin: false,
          path: Routes.wishlist,
        ),
        isNull,
      );
    });

    test('guests may still review their cart', () {
      expect(
        authRedirect(
          isAuthenticated: false,
          isAdmin: false,
          path: Routes.cart,
        ),
        isNull,
      );
    });

    test('checkout still requires a session', () {
      final redirect = authRedirect(
        isAuthenticated: false,
        isAdmin: false,
        path: Routes.checkout,
      );
      expect(redirect, isNotNull);
      expect(redirect, contains('/sign-in'));
      expect(redirect, contains('redirect=%2Fcheckout'));
    });

    test('authenticated shoppers reach the wishlist', () {
      expect(
        authRedirect(
          isAuthenticated: true,
          isAdmin: false,
          path: Routes.wishlist,
        ),
        isNull,
      );
    });

    test('signed-out invoice deep link bounces to sign-in with return path',
        () {
      final redirect = authRedirect(
        isAuthenticated: false,
        isAdmin: false,
        path: '/order-invoice/ord-1',
      );
      expect(redirect, isNotNull);
      expect(redirect, contains('/sign-in'));
      expect(redirect, contains('redirect=%2Forder-invoice%2Ford-1'));
    });

    test('authenticated shoppers reach the invoice route', () {
      expect(
        authRedirect(
          isAuthenticated: true,
          isAdmin: false,
          path: '/order-invoice/ord-1',
        ),
        isNull,
      );
    });
  });
}
