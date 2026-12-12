import 'dart:async';

import 'package:al_batal_elite/core/entities/collection.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/entities/profile.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_coupon.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_customer.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_image_entry.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_order.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_sales.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_variant.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_wholesale_price_entry.dart';
import 'package:al_batal_elite/features/admin/domain/entities/instapay_proof.dart';
import 'package:al_batal_elite/features/admin/domain/entities/low_stock_variant.dart';
import 'package:al_batal_elite/features/admin/domain/entities/paymob_refund_review.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_catalog_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_collections_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_coupons_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_customers_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_instapay_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_refund_reviews_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_reviews_port.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_sales_port.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_dashboard_page.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:al_batal_elite/features/admin/presentation/widgets/admin_sidebar.dart';
import 'package:al_batal_elite/features/auth/domain/entities/auth_outcome.dart';
import 'package:al_batal_elite/features/auth/domain/repositories/auth_repository.dart';
import 'package:al_batal_elite/features/auth/domain/repositories/profile_repository.dart';
import 'package:al_batal_elite/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/product_review.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/reviews_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/customer_invoice_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/reviews_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/order_card.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/status_progress.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/app_router.dart';
import 'package:al_batal_elite/shared/routing/auth_refresh_notifier.dart';
import 'package:al_batal_elite/shared/services/connectivity_gate.dart';
import 'package:al_batal_elite/shared/services/service_locator.dart';
import 'package:al_batal_elite/shared/services/share_service.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fetch_related_stub.dart';
import '../../helpers/memory_storefront_persistence.dart';

void main() {
  testWidgets('protected route redirects while unauthenticated',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    // /cart and /wishlist are guest-accessible (P2-34), so the orders
    // history stands in as the gated route. The redirect fires before the
    // page builds, so this harness needs no orders providers.
    harness.router.go('/profile/orders');
    await _settle(tester);

    expect(harness.currentPath, '/sign-in');
    expect(harness.currentQueryParameters['redirect'], '/profile/orders');
  });

  testWidgets('cart stays public for guests (no sign-in bounce)',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    harness.router.go('/cart');
    await _settle(tester);

    // Guests may review the cart they are building — no redirect.
    expect(harness.currentPath, '/cart');
    expect(harness.currentQueryParameters.containsKey('redirect'), isFalse);
  });

  testWidgets('wishlist stays public across auth transitions (P2-34)',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    // Unauthenticated: /wishlist is browsable locally — no sign-in bounce.
    harness.router.go('/wishlist');
    await _settle(tester);
    expect(harness.currentPath, '/wishlist');
    expect(harness.currentQueryParameters.containsKey('redirect'), isFalse);

    // Sign-in flows through the repository stream into AuthCubit; the
    // wishlist simply gains cloud sync, still on the same route.
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);

    harness.router.go('/wishlist');
    await _settle(tester);
    expect(harness.currentPath, '/wishlist');

    // Sign-out: the router must NOT leave /wishlist — guests keep their
    // local list (no reactive redirect away).
    await harness.authCubit.signOut();
    await _settle(tester);

    expect(harness.currentPath, '/wishlist');
    expect(harness.currentQueryParameters.containsKey('redirect'), isFalse);
  });

  testWidgets('admin routes require an authenticated admin profile',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    harness.router.go('/admin');
    await _settle(tester);
    expect(harness.currentPath, '/sign-in');
    expect(harness.currentQueryParameters['redirect'], '/admin');

    // Authenticated but not an admin: bounced to the storefront home.
    harness.profile.isAdmin = false;
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);

    harness.router.go('/admin');
    await _settle(tester);
    expect(harness.currentPath, '/home');
  });

  testWidgets('the read-only reviews route resolves', (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/home');
    _registerProbe<ReviewsRepository>(_ProbeReviewsRepository());
    // P2-24: the product id rides the path; the loader page fetches it.
    harness.router.go('/reviews/p1');
    await _settle(tester);

    expect(harness.currentPath, '/reviews/p1');
    expect(find.byType(ReviewsPage), findsOneWidget);
  });

  testWidgets('an unmatched path renders the localized error page',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/home');
    harness.router.go('/no-such-route');
    await _settle(tester);

    expect(harness.isMatched, isFalse);
    expect(find.text('Something went wrong'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await _settle(tester);

    expect(harness.currentPath, '/home');
  });

  testWidgets('the customer invoice route resolves by order id',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/home');
    final order = Order(
      id: 'ORD-INV',
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: OrderStatus.paid,
      placedAt: DateTime(2026),
      paymentMethod: 'cod',
    );
    _registerProbe<OrdersRepository>(_ProbeOrdersRepository([order]));
    // The invoice route is session-gated (auth redirect covers the
    // `/order-invoice/:id` prefix); authenticate before navigating.
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);
    // P2-24: the order id rides the path; the loader page resolves it.
    harness.router.go('/order-invoice/ORD-INV');
    await _settle(tester);

    expect(harness.currentPath, '/order-invoice/ORD-INV');
    expect(find.byType(CustomerInvoicePage), findsOneWidget);
  });

  testWidgets('every admin route resolves under an admin session',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    harness.profile.isAdmin = true;
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);

    // Regression: the catalog hub pushed /admin/products, /admin/categories,
    // /admin/images and /admin/variants for months without any of them being
    // registered — every tile dead-ended on "Page Not Found". This probe
    // walks each admin path and fails when either the router redirects away
    // (double-guarded) or nothing matches at all (unregistered).
    const adminPaths = [
      '/admin',
      '/admin/orders',
      '/admin/orders/o-1',
      '/admin/inventory',
      '/admin/catalog',
      '/admin/products',
      '/admin/products/new',
      '/admin/products/p-1',
      '/admin/categories',
      '/admin/images/p-1',
      '/admin/variants/p-1',
      // Added 2026-09-16 with the coupon route, together with the admin
      // surfaces that were registered earlier but never listed here. Keep
      // this list equal to the registered set: the loop only protects paths
      // it actually walks.
      '/admin/reviews',
      '/admin/customers',
      '/admin/sales',
      '/admin/coupons',
      '/admin/collections',
      // InstaPay proof review queue (082): added with the route itself so
      // the walk above keeps covering every registered admin destination.
      '/admin/instapay',
      // Paymob refund-review queue (098): same rule — added with the
      // route so the walk keeps covering every registered destination.
      '/admin/refund-reviews',
    ];
    for (final path in adminPaths) {
      harness.router.go(path);
      await _settle(tester);
      expect(harness.currentPath, path,
          reason: 'admin route "$path" must resolve — a redirect away means '
              'it is double-guarded');
      // The path check above cannot catch an unregistered route on its own:
      // GoRouter keeps the requested URI and swaps in its error page, so the
      // assertion still passes. An empty match list is the real signal.
      expect(harness.isMatched, isTrue,
          reason: 'admin route "$path" rendered GoRouter\'s Page Not Found '
              'page — the path is not registered');
    }
  });

  testWidgets('the admin shell adds the desktop rail and navigates',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');
    harness.profile.isAdmin = true;
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);

    harness.router.go('/admin');
    await _settle(tester);
    expect(harness.currentPath, '/admin');
    expect(find.byType(AdminSidebar), findsOneWidget);

    final ordersTile = find.byKey(const ValueKey('adminNav_/admin/orders'));
    expect(tester.widget<ListTile>(ordersTile).selected, isFalse);

    await tester.tap(ordersTile);
    await _settle(tester);

    expect(harness.currentPath, '/admin/orders');
    expect(
      tester
          .widget<ListTile>(
              find.byKey(const ValueKey('adminNav_/admin/orders')))
          .selected,
      isTrue,
    );
  });

  testWidgets('admin cubit is scoped to the admin shell and disposed on exit',
      (tester) async {
    final harness = await _pumpRouter(tester, initialLocation: '/sign-in');

    harness.profile.isAdmin = true;
    harness.authRepository.authChanges.add(const Authenticated('user-1'));
    await _settle(tester);

    harness.router.go('/admin');
    await _settle(tester);
    final first = BlocProvider.of<AdminCubit>(
      tester.element(find.byType(AdminDashboardPage)),
    );

    // Admin screens share the one subtree cubit while the admin shell is up.
    harness.router.go('/admin/orders');
    await _settle(tester);
    final shared = BlocProvider.of<AdminCubit>(
      tester.element(find.byType(AdminOrdersPage)),
    );
    expect(identical(first, shared), isTrue);

    // Leaving admin must dispose the subtree cubit: no order/filter state
    // may cross visits.
    harness.router.go('/home');
    await _settle(tester);
    await tester.pump();
    expect(first.isClosed, isTrue);

    // Re-entering builds a fresh instance.
    harness.router.go('/admin');
    await _settle(tester);
    final reentered = BlocProvider.of<AdminCubit>(
      tester.element(find.byType(AdminDashboardPage)),
    );
    expect(identical(first, reentered), isFalse);
  });

  test('auth refresh notifier stops listening after disposal', () async {
    final controller = StreamController<AuthState>.broadcast();
    final notifier = AuthRefreshNotifier(controller.stream);
    var notifications = 0;
    notifier.addListener(() => notifications++);

    // Async (default) stream controllers deliver on a later microtask.
    controller.add(const AuthState(status: AuthStatus.unauthenticated));
    await Future<void>.delayed(Duration.zero);
    expect(notifications, 1);

    notifier.dispose();
    controller.add(const AuthState(status: AuthStatus.authenticated));
    await Future<void>.delayed(Duration.zero);
    expect(notifications, 1);
    await controller.close();
  });

  testWidgets('order card exposes no customer status mutation', (tester) async {
    final order = Order(
      id: 'ORD-1',
      items: const [],
      subtotal: Money.zero,
      shipping: Money.zero,
      total: Money.zero,
      status: OrderStatus.placed,
      placedAt: DateTime(2026),
      paymentMethod: 'Cash on Delivery',
    );

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => OrderCard(
          order: order,
          isCompleted: false,
          scheme: Theme.of(context).colorScheme,
        ),
      ),
    ));

    // §6 refined the blanket rule: the customer-safe Reorder action is
    // allowed on order cards; status-mutation affordances are not. The
    // empty-item card renders Reorder disabled (nothing to re-add). The
    // Stitch Track Order action only expands the read-only timeline.
    expect(find.byKey(const ValueKey('orderTrack_ORD-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('orderReorder_ORD-1')), findsOneWidget);
    expect(find.byType(TextButton), findsNWidgets(2));
    expect(find.byIcon(Icons.restart_alt), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
    expect(find.byType(StatusProgress), findsOneWidget);
  });
}

/// Advances the router past navigation and page-transition frames.
///
/// Deliberately bounded rather than `pumpAndSettle`: the storefront owns
/// indeterminate progress indicators and tickers that never quiesce, and the
/// assertions below read [GoRouter] configuration, which settles before the
/// transition animation finishes.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Registers [instance] as the composition-root probe for [T] (P2-24
/// loader routes resolve their repositories through GetIt) and removes
/// it again at teardown.
void _registerProbe<T extends Object>(T instance) {
  if (getIt.isRegistered<T>()) getIt.unregister<T>();
  getIt.registerSingleton<T>(instance);
  addTearDown(() {
    if (getIt.isRegistered<T>()) getIt.unregister<T>();
  });
}

final class _ProbeReviewsRepository implements ReviewsRepository {
  @override
  Future<Result<List<ProductReview>>> fetchForProduct(String productId) async =>
      const Success(<ProductReview>[]);

  @override
  Future<Result<ProductReview>> submit({
    required String productId,
    required int rating,
    required String text,
    List<int>? photoBytes,
  }) async =>
      const Failure(AppError('probe'));
}

final class _ProbeOrdersRepository implements OrdersRepository {
  _ProbeOrdersRepository(this.orders);

  final List<Order> orders;

  @override
  Future<Result<List<Order>>> readOrders() async => Success(orders);

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    for (final order in orders) {
      if (order.id == orderId) return Success(order);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async => const Success(null);
}

/// Boots a [MaterialApp.router] around [createAppRouter] with the minimum
/// cubit set the shell and cart route require.
Future<_RouterHarness> _pumpRouter(
  WidgetTester tester, {
  required String initialLocation,
}) async {
  final authRepository = _StubAuthRepository();
  final profileRepository = _StubProfileRepository();
  final adminRepo = _RouteProbeAdminRepository();
  final authCubit = AuthCubit(
    authRepository: authRepository,
    profileRepository: profileRepository,
  );
  // Resolve the session before the first frame so the sign-in CTA is not
  // stuck in the loading state (AuthStatus.initial counts as loading).
  await authCubit.checkSession();
  final refreshNotifier = AuthRefreshNotifier(authCubit.stream);
  final router = createAppRouter(
    authCubit,
    initialLocation: initialLocation,
    refreshListenable: refreshNotifier,
  );
  // Storefront cubits are created by the tree so BlocProvider owns their
  // disposal (CatalogCubit holds a periodic timer that would otherwise trip
  // the "Timer is still pending" test invariant). AuthCubit is injected
  // because the tests need a handle on it, so the harness disposes it.
  final persistence = MemoryStorefrontPersistence();

  addTearDown(() async {
    router.dispose();
    refreshNotifier.dispose();
    await authCubit.close();
    await authRepository.close();
    if (getIt.isRegistered<AdminRepository>()) {
      getIt.unregister<AdminRepository>();
    }
    if (getIt.isRegistered<AdminReviewsPort>()) {
      getIt.unregister<AdminReviewsPort>();
    }
    if (getIt.isRegistered<AdminCustomersPort>()) {
      getIt.unregister<AdminCustomersPort>();
    }
    if (getIt.isRegistered<AdminCouponsPort>()) {
      getIt.unregister<AdminCouponsPort>();
    }
    if (getIt.isRegistered<AdminCollectionsPort>()) {
      getIt.unregister<AdminCollectionsPort>();
    }
    if (getIt.isRegistered<AdminCatalogPort>()) {
      getIt.unregister<AdminCatalogPort>();
    }
    if (getIt.isRegistered<AdminSalesPort>()) {
      getIt.unregister<AdminSalesPort>();
    }
    if (getIt.isRegistered<AdminInstapayPort>()) {
      getIt.unregister<AdminInstapayPort>();
    }
    if (getIt.isRegistered<StorageService>()) {
      getIt.unregister<StorageService>();
    }
    if (getIt.isRegistered<ConnectivityGate>()) {
      getIt.unregister<ConnectivityGate>();
    }
    if (getIt.isRegistered<ShareService>()) {
      getIt.unregister<ShareService>();
    }
  });
  if (getIt.isRegistered<AdminRepository>()) {
    getIt.unregister<AdminRepository>();
  }
  getIt.registerSingleton<AdminRepository>(adminRepo);
  // Single-concern admin pages resolve narrow ports at the composition
  // root (audit Top-5 #5 ISP); the probe implements the facade, hence
  // every narrow port, so it serves all registrations.
  if (getIt.isRegistered<AdminReviewsPort>()) {
    getIt.unregister<AdminReviewsPort>();
  }
  getIt.registerSingleton<AdminReviewsPort>(adminRepo);
  if (getIt.isRegistered<AdminCustomersPort>()) {
    getIt.unregister<AdminCustomersPort>();
  }
  getIt.registerSingleton<AdminCustomersPort>(adminRepo);
  if (getIt.isRegistered<AdminCouponsPort>()) {
    getIt.unregister<AdminCouponsPort>();
  }
  getIt.registerSingleton<AdminCouponsPort>(adminRepo);
  if (getIt.isRegistered<AdminCollectionsPort>()) {
    getIt.unregister<AdminCollectionsPort>();
  }
  getIt.registerSingleton<AdminCollectionsPort>(adminRepo);
  if (getIt.isRegistered<AdminCatalogPort>()) {
    getIt.unregister<AdminCatalogPort>();
  }
  getIt.registerSingleton<AdminCatalogPort>(adminRepo);
  if (getIt.isRegistered<AdminSalesPort>()) {
    getIt.unregister<AdminSalesPort>();
  }
  getIt.registerSingleton<AdminSalesPort>(adminRepo);
  if (getIt.isRegistered<AdminInstapayPort>()) {
    getIt.unregister<AdminInstapayPort>();
  }
  getIt.registerSingleton<AdminInstapayPort>(const _RouteProbeInstapayPort());
  if (getIt.isRegistered<AdminRefundReviewsPort>()) {
    getIt.unregister<AdminRefundReviewsPort>();
  }
  getIt
      .registerSingleton<AdminRefundReviewsPort>(const _RouteProbeRefundPort());
  // The /admin/images/:id builder resolves storage at the composition
  // root now (audit P1 constructor injection) — the route probe needs it
  // registered even though its assertions never touch images.
  if (getIt.isRegistered<StorageService>()) {
    getIt.unregister<StorageService>();
  }
  getIt.registerSingleton<StorageService>(_ProbeStorageService());
  // The /admin/orders builder resolves the share sink at the composition
  // root now (audit P1), for the same reason as storage above: the probe
  // needs the registration to exist even though it never taps export.
  if (getIt.isRegistered<ShareService>()) {
    getIt.unregister<ShareService>();
  }
  getIt.registerSingleton<ShareService>(const _NoOpShareService());
  // AppShell reads the offline gate from GetIt. Unstarted: current is true,
  // so the banner stays hidden and routing assertions are unaffected.
  if (getIt.isRegistered<ConnectivityGate>()) {
    getIt.unregister<ConnectivityGate>();
  }
  getIt.registerSingleton<ConnectivityGate>(ConnectivityGate());

  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: authCubit),
      BlocProvider(create: (_) => CatalogCubit(const _StubCatalogRepository())),
      BlocProvider(create: (_) => WishlistCubit(persistence)),
      BlocProvider(create: (_) => CartCubit(persistence)),
    ],
    child: MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  ));
  await _settle(tester);

  return _RouterHarness(
    router: router,
    authCubit: authCubit,
    authRepository: authRepository,
    profile: profileRepository,
  );
}

final class _RouterHarness {
  const _RouterHarness({
    required this.router,
    required this.authCubit,
    required this.authRepository,
    required this.profile,
  });

  final GoRouter router;
  final AuthCubit authCubit;
  final _StubAuthRepository authRepository;
  final _StubProfileRepository profile;

  String get currentPath => router.routerDelegate.currentConfiguration.uri.path;

  /// Whether the current location actually resolved to a route.
  ///
  /// [currentPath] cannot answer this: when no route matches, GoRouter keeps
  /// the *requested* URI in `currentConfiguration.uri` and renders its
  /// "Page Not Found" page instead, so an unregistered path still reports
  /// itself as the current one. Only the match list reveals that.
  bool get isMatched =>
      router.routerDelegate.currentConfiguration.matches.isNotEmpty;

  Map<String, String> get currentQueryParameters =>
      router.routerDelegate.currentConfiguration.uri.queryParameters;
}

/// The share sink the route probe registers but never uses: only the
/// registration needs to exist for the /admin/orders builder to resolve.
final class _NoOpShareService implements ShareService {
  const _NoOpShareService();

  @override
  Future<void> shareText(String message) async {}

  @override
  Future<void> shareFile({
    required String fileName,
    required String content,
    required String mimeType,
  }) async {}
}

final class _StubAuthRepository implements AuthRepository {
  @override
  Future<Result<void>> completeOAuthCallback(Uri uri) async =>
      const Success(null);

  final authChanges = StreamController<Authenticated?>.broadcast();

  @override
  Stream<Authenticated?> get authStateChanges => authChanges.stream;

  @override
  Future<Result<Authenticated?>> checkSession() async => const Success(null);

  @override
  Future<Result<AuthOutcome>> signUp({
    required String email,
    required String password,
    String? fullName,
  }) async =>
      const Success(ConfirmationRequired());

  @override
  Future<Result<Authenticated>> signIn({
    required String email,
    required String password,
  }) async =>
      const Success(Authenticated('user-1'));

  @override
  Future<Result<void>> resetPassword(String email) async => const Success(null);

  @override
  Future<Result<void>> updatePassword(String newPassword) async =>
      const Success(null);

  @override
  Future<Result<void>> signOut() async => const Success(null);

  @override
  Future<Result<void>> deleteAccount({required String email}) async =>
      const Success(null);

  Future<void> close() => authChanges.close();
}

final class _StubProfileRepository implements ProfileRepository {
  bool isAdmin = false;

  @override
  Future<Result<Profile?>> readProfile(String userId) async =>
      Success(Profile(id: userId, isAdmin: isAdmin));

  @override
  Future<Result<void>> upsertProfile(Profile profile) async =>
      const Success(null);
}

/// Storage double for the composition-root resolution in the route
/// probe: nothing here is asserted, it only has to construct.
final class _ProbeStorageService extends StorageService {
  _ProbeStorageService() : super(client: null);

  @override
  String getProductImageUrl(String storagePath) => 'https://probe/$storagePath';
}

/// Catalog double with no products: the routing tests only need the cubit to
/// resolve without network access.
final class _StubCatalogRepository
    with FetchRelatedFromProducts
    implements CatalogRepository {
  const _StubCatalogRepository();

  @override
  Future<Result<List<Product>>> fetchProducts() async => const Success([]);

  @override
  Future<Result<List<String>>> fetchCategories() async => const Success([]);

  @override
  Future<Result<Product>> fetchProductById(String id) async =>
      const Failure(AppError('Product not found.'));

  @override
  Product? findProductById(String id) => null;

  @override
  List<String> get defaultCategories => const [];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success<List<FlashSale>>([]);
}

/// Empty InstaPay queue for the route probe: the review page only needs the
/// port to resolve and answer its initial load. Deliberately separate from
/// [_RouteProbeAdminRepository] — the facade does not implement this port.
final class _RouteProbeInstapayPort implements AdminInstapayPort {
  const _RouteProbeInstapayPort();

  @override
  Future<Result<List<InstapayProof>>> listPendingProofs() async =>
      const Success(<InstapayProof>[]);

  @override
  Future<Result<void>> reviewProof(
    String proofId, {
    required bool approve,
    String? note,
  }) async =>
      const Success(null);

  @override
  Future<Result<String>> signedProofUrl(String storagePath) async =>
      const Success('https://probe/signed');

  @override
  Future<Result<InstapayOcrResult>> scanProof(String proofId) async =>
      const Success(
        InstapayOcrResult(
            amountsMinor: [], references: [], matchesTotal: false),
      );
}

/// Empty Paymob refund queue for the route probe (098): the review page
/// only needs the port to resolve and answer its initial load.
final class _RouteProbeRefundPort implements AdminRefundReviewsPort {
  const _RouteProbeRefundPort();

  @override
  Future<Result<List<PaymobRefundReview>>> listPendingReviews() async =>
      const Success(<PaymobRefundReview>[]);

  @override
  Future<Result<void>> reviewRefundReview(
    String reviewId, {
    required bool approve,
    String? note,
  }) async =>
      const Success(null);
}

/// Empty admin repository for the route probe: the admin pages built by
/// the probed routes only need their repositories to resolve — they show
/// their own empty/error states, which the assertions never inspect.
final class _RouteProbeAdminRepository implements AdminRepository {
  @override
  Future<Result<List<AdminCoupon>>> fetchCoupons() async =>
      const Success(<AdminCoupon>[]);

  @override
  Future<Result<AdminCoupon>> createCoupon({
    required String code,
    required int discountMinor,
    String? description,
  }) async =>
      const Failure(AppError('not implemented'));

  @override
  Future<Result<void>> setCouponActive(String id, bool active) async =>
      const Success(null);

  @override
  Future<Result<List<PendingReviewRow>>> fetchPendingReviews() async =>
      const Success(<PendingReviewRow>[]);

  @override
  Future<Result<void>> setReviewStatus(String id, String status) async =>
      const Success(null);

  @override
  Future<Result<void>> replyToReview(String id, String reply) async =>
      const Success(null);

  @override
  Future<Result<List<AdminWholesalePriceEntry>>> fetchWholesalePrices() async =>
      const Success(<AdminWholesalePriceEntry>[]);

  @override
  Future<Result<void>> upsertWholesalePrice(
          {required String productId, required int priceMinor}) async =>
      const Success(null);

  @override
  Future<Result<void>> deleteWholesalePrice(String productId) async =>
      const Success(null);

  @override
  Future<Result<List<Collection>>> fetchCollections() async =>
      const Success(<Collection>[]);

  @override
  Future<Result<String>> upsertCollection({
    String? id,
    required String name,
    String? slug,
    String? description,
    String? imageUrl,
    int sortOrder = 0,
    bool isActive = true,
  }) async =>
      const Failure(AppError('collection writes unavailable in this fake'));

  @override
  Future<Result<void>> setCollectionActive(String id, bool active) async =>
      const Success(null);

  @override
  Future<Result<void>> setCollectionProducts(
          String collectionId, List<String> productIds) async =>
      const Success(null);

  @override
  Future<Result<List<String>>> fetchCollectionProductIds(
          String collectionId) async =>
      const Success(<String>[]);

  @override
  Future<
      Result<
          ({
            List<AdminCustomer> customers,
            int? total,
            CustomerCursor? nextCursor,
          })>> fetchCustomers({
    String? query,
    CustomerCursor? cursor,
    int limit = defaultCustomersPageSize,
  }) async =>
      const Success((customers: <AdminCustomer>[], total: 0, nextCursor: null));

  @override
  Future<Result<void>> setMembershipTier(String profileId, String tier) async =>
      const Success(null);

  @override
  Future<bool> isCurrentUserAdmin() async => true;

  @override
  Future<Result<List<AdminOrder>>> getAllOrders(
          {AdminOrderStatus? status, int limit = 50}) async =>
      const Success([]);

  @override
  Future<Result<AdminOrder?>> getOrderDetails(String orderId) async =>
      const Success(null);

  @override
  Future<Result<void>> updateOrderStatus(
          String orderId, AdminOrderStatus status,
          {String? trackingNumber, String? carrier}) async =>
      const Success(null);

  @override
  Future<Result<List<LowStockVariant>>> getLowStockProducts(
          {int threshold = 5}) async =>
      const Success([]);

  @override
  Future<Result<AdminSalesOverview>> getSalesOverview({int days = 14}) async =>
      const Success(AdminSalesOverview(
        revenueByDay: [],
        topProducts: [],
        statusCounts: [],
      ));

  @override
  Future<Result<void>> updateStock(String variantId, int newStock) async =>
      const Success(null);

  @override
  Future<Result<String>> adminUpsertProduct({
    String? id,
    required String name,
    required String slug,
    String? description,
    String? composition,
    String? care,
    String? origin,
    int? widthCm,
    int? gsm,
    bool? sellByLength,
    double? minCutMeters,
    required String categoryId,
    required Money basePrice,
    required bool isActive,
  }) async =>
      const Success('probe');

  @override
  Future<Result<String>> adminUpsertVariant({
    required String productId,
    required String size,
    required String color,
    required int stock,
    Money? priceOverride,
  }) async =>
      const Success('probe');

  @override
  Future<Result<void>> adminSetProductImages(
          String productId, List<String> storagePaths) async =>
      const Success(null);

  @override
  Future<Result<List<AdminVariant>>> getVariants(String productId) async =>
      const Success([]);

  @override
  Future<Result<List<String>>> getProductImagePaths(String productId) async =>
      const Success([]);

  @override
  Future<Result<List<AdminImageEntry>>> getProductImageGallery(
          String productId) async =>
      const Success([]);

  @override
  Future<Result<void>> setProductImageAlt(
          String productId, String storagePath, String? alt) async =>
      const Success(null);

  @override
  Future<Result<void>> setProductImagePrimary(
          String productId, String storagePath) async =>
      const Success(null);

  @override
  Future<Result<AdminProduct?>> getProductById(String productId) async =>
      const Success(null);

  @override
  Future<Result<List<AdminProduct>>> getAllProducts() async =>
      const Success([]);

  @override
  Future<Result<List<AdminCategory>>> getAllCategories() async =>
      const Success([]);

  @override
  Future<Result<String>> adminCreateCategory({
    required String name,
    String? slug,
    int sortOrder = 0,
  }) async =>
      const Failure(AppError('category writes not used by this fake'));

  @override
  Future<Result<void>> adminUpdateCategory({
    required String id,
    required String name,
    required String slug,
    required bool isActive,
    required int sortOrder,
  }) async =>
      const Failure(AppError('category writes not used by this fake'));

  @override
  Future<Result<void>> markOrderRefunded(String orderId,
          {String? note}) async =>
      const Failure(AppError('refund writes not used by this fake'));
}
