import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_repository.dart';
import 'package:al_batal_elite/features/addresses/presentation/cubit/addresses_cubit.dart';
import 'package:al_batal_elite/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/pending_order.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/checkout_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/orders_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/reorder_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/cart_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/checkout_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/orders_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../fixtures/local_catalog_repository.dart';
import 'memory_storefront_persistence.dart';
import 'stub_auth_repositories.dart';

/// Minimal whole-facade stub for the checkout + address cubits. No remote,
/// no secrets, no side effects — enough to render the audited screens.
class ExperienceCheckoutRepository
    implements CheckoutRepository, AddressRepository {
  @override
  Future<Result<List<Address>>> read() async => const Success([]);

  @override
  Future<Result<void>> save(List<Address> addresses) async =>
      const Success(null);

  @override
  Future<Result<PendingOrder>> placeOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required Address? address,
    String? couponCode,
    String? idempotencyKey,
  }) async =>
      Success(PendingOrder(
        orderId: 'ORD-PROBE',
        subtotal: const Money.egp(100),
        shipping: const Money.egp(10),
        total: const Money.egp(110),
        expiresAt: DateTime(2030),
      ));
}

Widget experienceApp(
  Widget home, {
  Locale? locale,
  double textScale = 1.0,
}) {
  // A real router is required: several audited pages read GoRouterState for
  // redirect targets even before any tap.
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, __) => home),
      // Auth pages redirect on session resolution; give those pushes a
      // harmless destination so the probe stays on the audited screen.
      GoRoute(
        path: '/:path(.*)',
        builder: (_, __) => const Scaffold(body: SizedBox.shrink()),
      ),
    ],
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: router,
    builder: (context, child) => MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

Widget experienceAuthApp(
  Widget child, {
  Locale? locale,
  double textScale = 1.0,
}) {
  // Seed the settled guest state before the page's BlocListener subscribes:
  // a listener that saw a real transition would navigate away from the
  // screen under test (sign-up redirects on unauthenticated).
  final auth = AuthCubit(
    authRepository: StubAuthRepository(),
    profileRepository: StubProfileRepository(),
  );
  (auth as dynamic).emit(const AuthState(status: AuthStatus.unauthenticated));
  return experienceApp(
    BlocProvider<AuthCubit>.value(value: auth, child: child),
    locale: locale,
    textScale: textScale,
  );
}

Widget experienceCartApp({Locale? locale, double textScale = 1.0}) =>
    experienceApp(
      BlocProvider<CartCubit>(
        create: (_) => CartCubit(MemoryStorefrontPersistence()),
        child: const CartPage(),
      ),
      locale: locale,
      textScale: textScale,
    );

Widget experienceCheckoutApp({Locale? locale, double textScale = 1.0}) {
  final store = MemoryStorefrontPersistence();
  final repo = ExperienceCheckoutRepository();
  return experienceApp(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => CartCubit(store)),
        BlocProvider(create: (_) => WishlistCubit(store)),
        BlocProvider(create: (_) => OrdersCubit(store)),
        BlocProvider(create: (_) => AddressesCubit(repo)),
      ],
      child: CheckoutPage(checkoutRepository: repo),
    ),
    locale: locale,
    textScale: textScale,
  );
}

Widget experienceOrdersApp({Locale? locale, double textScale = 1.0}) {
  final store = MemoryStorefrontPersistence();
  return experienceApp(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => OrdersCubit(store)),
        BlocProvider(
            create: (_) => ReorderCubit(
                  catalog: LocalCatalogRepository(),
                  addToCart: (_, {color = '', length = '', quantity = 1}) {},
                )),
      ],
      child: const OrdersPage(),
    ),
    locale: locale,
    textScale: textScale,
  );
}
