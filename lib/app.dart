import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'core/entities/product.dart';
import 'core/entities/profile.dart';
import 'features/addresses/domain/repositories/address_repository.dart';
import 'features/addresses/presentation/cubit/addresses_cubit.dart';
import 'features/admin/domain/repositories/admin_access_port.dart';
import 'features/admin/domain/repositories/admin_catalog_port.dart';
import 'features/admin/domain/repositories/admin_customers_port.dart';
import 'features/admin/domain/repositories/admin_orders_port.dart';
import 'features/admin/domain/repositories/admin_sales_port.dart';
import 'features/admin/presentation/cubit/admin_cubit.dart';
import 'features/admin/presentation/cubit/admin_low_stock_cubit.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/domain/repositories/order_snapshot_port.dart';
import 'features/auth/domain/repositories/profile_repository.dart';
import 'features/auth/presentation/cubit/auth_cubit.dart';
import 'features/onboarding/domain/repositories/onboarding_repository.dart';
import 'features/onboarding/presentation/cubit/onboarding_cubit.dart';
import 'features/settings/domain/repositories/settings_repository.dart';
import 'features/settings/presentation/cubit/settings_cubit.dart';
import 'features/settings/presentation/cubit/settings_state.dart';
import 'features/storefront/domain/repositories/cart_repository.dart';
import 'features/storefront/domain/repositories/catalog_repository.dart';
import 'features/storefront/domain/repositories/orders_repository.dart';
import 'features/storefront/domain/repositories/recent_searches_store.dart';
import 'features/storefront/domain/repositories/recently_viewed_store.dart';
import 'features/storefront/domain/repositories/wholesale_price_source.dart';
import 'features/storefront/domain/repositories/wishlist_repository.dart';
import 'features/storefront/presentation/cubit/cart_cubit.dart';
import 'features/storefront/presentation/cubit/cart_hydration.dart';
import 'features/storefront/presentation/cubit/catalog_cubit.dart';
import 'features/storefront/presentation/cubit/orders_cubit.dart';
import 'features/storefront/presentation/cubit/recent_searches_cubit.dart';
import 'features/storefront/presentation/cubit/recently_viewed_cubit.dart';
import 'features/storefront/presentation/cubit/reorder_cubit.dart';
import 'features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'generated/l10n/app_localizations.dart';
import 'shared/components/app_lock_gate.dart';
import 'shared/components/push_verification_listener.dart';
import 'shared/routing/app_router.dart';
import 'shared/routing/app_routes.dart';
import 'shared/routing/auth_refresh_notifier.dart';
import 'shared/services/analytics_screen_tracker.dart';
import 'shared/services/analytics_service.dart';
import 'shared/services/biometric_service.dart';
import 'shared/services/connectivity_gate.dart';
import 'shared/services/deep_link_parser.dart';
import 'shared/services/deep_link_service.dart';
import 'shared/services/env_config.dart';
import 'shared/services/logger.dart';
import 'shared/services/notification_service.dart';
import 'shared/services/push_service.dart';
import 'shared/services/service_locator.dart';
import 'shared/smoke/smoke_harness.dart';
import 'shared/theme/app_theme.dart';
import 'shared/widgets/environment_banner.dart';

final class AlBatalApp extends StatefulWidget {
  const AlBatalApp({super.key, this.exitApp});

  /// Process-exit hook. Non-null ONLY in the debug smoke build
  /// (`lib/main_smoke.dart`), whose presence both arms and mounts the
  /// on-device smoke harness. Production entry points leave it null, so
  /// the harness never mounts there — the entry point is the gate.
  final SmokeExit? exitApp;

  @override
  State<AlBatalApp> createState() => _AlBatalAppState();
}

final class _AlBatalAppState extends State<AlBatalApp> {
  late final AuthCubit _authCubit;
  late final CartCubit _cartCubit;
  late final WishlistCubit _wishlistCubit;
  late final SettingsCubit _settingsCubit;
  late final CatalogCubit _catalogCubit;
  late final OrdersCubit _ordersCubit;
  late final AddressesCubit _addressesCubit;
  late final AuthRefreshNotifier _authRefreshNotifier;
  late final ReorderCubit _reorderCubit;
  late final RecentSearchesCubit _recentSearchesCubit;
  late final RecentlyViewedCubit _recentlyViewedCubit;
  late final GoRouter _router;
  late final GlobalKey<NavigatorState> _navigatorKey;
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<Uri>? _deepLinkSub;
  AnalyticsScreenTracker? _screenTracker;
  VoidCallback? _trackScreen;
  bool _ownsRecentlyViewedRegistration = false;

  @override
  void initState() {
    super.initState();
    _cartCubit = CartCubit(
      getIt<CartRepository>(),
      // Pagination-safe hydration: the loaded page is the fast path, and a
      // cart line outside it is fetched by id instead of being dropped.
      productLookup: (id) async {
        final catalog = getIt<CatalogRepository>();
        final cached = catalog.findProductById(id);
        if (cached != null) return cached;
        final result = await catalog.fetchProductById(id);
        return result.when(success: (product) => product, failure: (_) => null);
      },
      // Pagination-safe hydration: one query for every id that is not in
      // the synchronous index, instead of one query per cart line.
      productBatchLookup: (ids) async {
        final unique = <String>{...ids}.toList();
        if (unique.isEmpty) return const <Product>[];
        final catalog = getIt<CatalogRepository>();
        // Type-test the capability: calling the name on CatalogRepository
        // binds the extension and never reaches the paginated repository.
        final paging = catalog is CatalogPagingRepository
            ? catalog as CatalogPagingRepository
            : null;
        final result = paging != null
            ? await paging.fetchProductsByIds(unique)
            : await catalog.fetchProductsByIds(unique);
        return result.when(
          success: (products) => products,
          failure: (_) => const <Product>[],
        );
      },
      // B2B (078): negotiated prices ride on live fetches; the cart
      // re-attaches them for wholesale sessions (restore + tier mirror).
      wholesalePrices: getIt<WholesalePriceSource>(),
      analytics: getIt.isRegistered<AnalyticsService>()
          ? getIt<AnalyticsService>()
          : null,
    );
    _settingsCubit = SettingsCubit(
      getIt<SettingsRepository>(),
      // Composition-root probe: settings tests pump the
      // shell without the notification store registered.
      notificationPrefs: getIt.isRegistered<NotificationPrefsStore>()
          ? getIt<NotificationPrefsStore>()
          : null,
      // Permission is requested from the user-initiated
      // toggle, never at launch (OneSignal guidance).
      notifications: getIt.isRegistered<NotificationService>()
          ? getIt<NotificationService>()
          : null,
      // §15: the app-lock toggle lives in Settings and flows
      // through this cubit (the page never touches DI), so the
      // opt-in that arms [AppLockGate] is finally reachable.
      biometrics: getIt.isRegistered<BiometricService>()
          ? getIt<BiometricService>()
          : null,
      appLockStore: getIt.isRegistered<AppLockPrefsStore>()
          ? getIt<AppLockPrefsStore>()
          : null,
      // Phase 3: the persisted analytics opt-out gates the funnel service.
      analytics: getIt.isRegistered<AnalyticsService>()
          ? getIt<AnalyticsService>()
          : null,
    )..load();
    // Task #8: pass the connectivity gate so offline loads are
    // tagged (cached restore / offline notice) instead of
    // surfacing as errors.
    _catalogCubit = CatalogCubit(getIt<CatalogRepository>(),
        gate: getIt<ConnectivityGate>());
    // P0-1 (reconciled): hydrate after the catalog settles so the id index
    // (or its persistent cache) is warm; a slow/failed load still restores
    // through the timeout/fallback in the helper.
    unawaited(restoreCartAfterCatalog(
      catalogLoad: _catalogCubit.load(),
      restoreCart: _cartCubit.restore,
    ));
    // The orders page owns the per-open refresh (orders_page.dart
    // initState); this app-scoped instance must stay I/O-free so the
    // first page open does not race a duplicate restore.
    _ordersCubit = OrdersCubit(getIt<OrdersRepository>());
    _addressesCubit = AddressesCubit(getIt<AddressRepository>())..load();
    _authCubit = AuthCubit(
      authRepository: getIt<AuthRepository>(),
      profileRepository: getIt<ProfileRepository>(),
      addressRepository: getIt<AddressRepository>(),
      orderSnapshots: getIt<OrderSnapshotPort>(),
    )..checkSession();
    _authRefreshNotifier = AuthRefreshNotifier(_authCubit.stream);
    _navigatorKey = GlobalKey<NavigatorState>();
    _router = createAppRouter(
      _authCubit,
      navigatorKey: _navigatorKey,
      refreshListenable: _authRefreshNotifier,
    );
    // One central screen-view hook: every GoRouter location change (and
    // refresh) reaches the tracker, which dedupes the path. Widgets never
    // emit screen views themselves.
    if (getIt.isRegistered<AnalyticsService>()) {
      _screenTracker = AnalyticsScreenTracker(getIt<AnalyticsService>());
      _trackScreen = () {
        final path = _router.routerDelegate.currentConfiguration.uri.path;
        _screenTracker?.record(path);
      };
      _router.routerDelegate.addListener(_trackScreen!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _trackScreen?.call();
      });
    }
    // Mirror the customer's membership tier into the cart estimate math
    // (premium = free shipping, migration 047). The authoritative perk
    // is applied server-side in create_checkout_order; this only keeps
    // the client's local estimate and order snapshot consistent.
    // Wishlist sync (Batch 3 #6): app-scoped so the auth listener below
    // can force a pull on sign-in; the tree gets the same instance.
    _wishlistCubit = WishlistCubit(
      getIt<WishlistRepository>(),
      alertStore: getIt.isRegistered<BackInStockAlertStore>()
          ? getIt<BackInStockAlertStore>()
          : null,
    )..restore();
    // Snapshot (not `false`): if the session check already completed
    // authenticated before this listener attaches, the first emission
    // must not masquerade as a guest→auth transition (verifier catch).
    var wasAuthenticated = _authCubit.state.isAuthenticated;
    var lastUserId = _authCubit.state.userId;
    _authSub = _authCubit.stream.listen((auth) {
      // P1-6: the encrypted stores are wiped by AuthCubit on sign-out; the
      // app-scoped cubits must not keep serving the previous user's data.
      // Guest → auth is deliberately NOT a reset (device-level guest
      // addresses stay available to the newly signed-in account).
      final userId = auth.userId;
      final previousUserId = lastUserId;
      lastUserId = userId;
      if (previousUserId != userId &&
          (previousUserId != null || userId == null)) {
        _addressesCubit.clear();
        _ordersCubit.clear();
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
      }
      _cartCubit.setPremiumMember(
        isPremium: auth.profile?.tier == MembershipTier.premium,
      );
      // B2B (078): attach/strip negotiated price lists with the tier —
      // metered line totals must match the server's cross-check.
      _cartCubit.setWholesaleViewer(
        isWholesale: auth.profile?.tier == MembershipTier.wholesale,
      );
      // Sign-in transition (guest → authenticated): pull + union-merge the
      // server wishlist. Sign-out keeps the local list (existing guest
      // behavior — the device list is shared, not per-account, until the
      // account-deletion wipe via clearAll).
      if (auth.isAuthenticated && !wasAuthenticated) {
        unawaited(_wishlistCubit.restore(force: true));
      }
      _syncPushIdentity(auth, wasAuthenticated: wasAuthenticated);
      wasAuthenticated = auth.isAuthenticated;
    });
    // A session restored before the listener attached has already
    // emitted its terminal state; link the push identity once here.
    _syncPushIdentity(_authCubit.state, wasAuthenticated: false);
    // One-tap reorder (feature-batch §6): app-scoped so the orders
    // surface stays GetIt-free; cart adds flow through the live cubit.
    _reorderCubit = ReorderCubit(
      catalog: getIt<CatalogRepository>(),
      addToCart: _cartCubit.add,
    );
    // Recent catalog searches (feature-batch §7): app-scoped like the
    // reorder cubit so pages stay GetIt-free.
    _recentSearchesCubit = RecentSearchesCubit(
      store: getIt<RecentSearchesStore>(),
    )..load();
    // Recently-viewed strip (#3): app-scoped; records flow from the
    // product-details cubit, the home page only reads.
    _recentlyViewedCubit = RecentlyViewedCubit(
      store: getIt<RecentlyViewedStore>(),
    )..load();
    // P2-3: the route builder hands this cubit to the details page so the
    // home strip updates in-session. The app owns the registration.
    if (!getIt.isRegistered<RecentlyViewedCubit>()) {
      getIt.registerSingleton<RecentlyViewedCubit>(_recentlyViewedCubit);
      _ownsRecentlyViewedRegistration = true;
    }
    // Inbound deep links (feature-batch §5): parse → navigate. The
    // service swallows plugin errors on platforms without link support
    // so VM tests and web builds degrade to silence.
    _deepLinkSub = getIt<DeepLinkService>()
        .incoming()
        .listen(_handleDeepLink, onError: (Object _) {});
    // §15: the biometric app lock is owned by [AppLockGate], installed
    // around the shell in [build]. It locks on the very first frame and
    // releases only on a real authentication (audit fix — the previous
    // inline flow failed OPEN and locked only after an awaited probe).
  }

  void _syncPushIdentity(AuthState auth, {required bool wasAuthenticated}) {
    if (!getIt.isRegistered<PushService>()) return;
    final userId = auth.userId;
    if (auth.isAuthenticated && userId != null && userId.isNotEmpty) {
      unawaited(getIt<PushService>().login(userId));
    } else if (wasAuthenticated && !auth.isAuthenticated) {
      unawaited(getIt<PushService>().logout());
    }
  }

  void _handleDeepLink(Uri uri) {
    final link = parseDeepLink(
      uri,
      webBase: Uri.parse(EnvConfig.webBaseUrl),
    );
    // Route builders live on [Routes] so a path change can never leave a
    // stale literal behind (audit code-quality finding).
    // `go` (not `push`): a link can arrive while the splash route is still
    // resolving. `push` would stack above it, and the splash's delayed
    // `go(home)` would then replace the whole stack and discard the link.
    // `go` replaces the splash route, so its mounted guard suppresses the
    // destination overwrite (T12A).
    if (link is ProductDeepLink) {
      _router.go(Routes.product(link.productId));
    } else if (link is CatalogDeepLink) {
      _router.go(Routes.catalogWithQuery(link.query));
    } else if (link is ResetPasswordDeepLink) {
      _router.go(Routes.resetPassword);
    } else if (link is OAuthCallbackDeepLink) {
      unawaited(_completeOAuthCallback(link.uri));
    }
  }

  /// Hands the OAuth callback URI to the auth SDK, then refreshes the
  /// cubit. The URI carries a single-use auth code, so only a generic
  /// failure message is ever logged.
  Future<void> _completeOAuthCallback(Uri uri) async {
    final result = await getIt<AuthRepository>().completeOAuthCallback(uri);
    if (!mounted || _authCubit.isClosed) return;
    result.when(
      success: (_) {},
      failure: (_) =>
          Log.w('oauth callback failed', category: LogCategory.auth),
    );
    await _authCubit.checkSession();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _deepLinkSub?.cancel();
    if (_trackScreen != null) {
      _router.routerDelegate.removeListener(_trackScreen!);
    }
    _router.dispose();
    if (getIt.isRegistered<AnalyticsService>()) {
      // The app owns the singleton's lifetime; cancelling the flush timer
      // here is what keeps widget-test teardown free of pending timers.
      getIt<AnalyticsService>().dispose();
    }
    _authRefreshNotifier.dispose();
    _reorderCubit.close();
    _recentSearchesCubit.close();
    if (_ownsRecentlyViewedRegistration &&
        getIt.isRegistered<RecentlyViewedCubit>()) {
      getIt.unregister<RecentlyViewedCubit>();
    }
    _recentlyViewedCubit.close();
    _settingsCubit.close();
    _catalogCubit.close();
    _ordersCubit.close();
    _addressesCubit.close();
    // Both are created in initState and owned by this widget.
    _cartCubit.close();
    _wishlistCubit.close();
    _authCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // §15: cold-start app lock. [AppLockGate] wraps the shell and renders a
    // localized, retry-able lock screen until the user authenticates;
    // [AppLockGate.child] is not inflated while locked. Null services
    // (registered-nothing tests, unsupported platform) make it a pass-through.
    return AppLockGate(
        biometrics: getIt.isRegistered<BiometricService>()
            ? getIt<BiometricService>()
            : null,
        prefs: getIt.isRegistered<AppLockPrefsStore>()
            ? getIt<AppLockPrefsStore>()
            : null,
        // Escape hatch: a user who cannot authenticate is never trapped.
        // Signing out clears the session + local PII snapshots BEFORE the
        // gate unlocks, so this is not a bypass.
        onSignOut: _authCubit.signOut,
        child: MultiBlocProvider(
            providers: [
              BlocProvider(
                  create: (_) => OnboardingCubit(
                        getIt<OnboardingRepository>(),
                      )),
              BlocProvider.value(value: _settingsCubit),
              BlocProvider.value(value: _catalogCubit),
              BlocProvider.value(value: _cartCubit),
              BlocProvider.value(value: _wishlistCubit),
              BlocProvider.value(value: _ordersCubit),
              BlocProvider.value(value: _reorderCubit),
              BlocProvider.value(value: _recentSearchesCubit),
              BlocProvider.value(value: _recentlyViewedCubit),
              BlocProvider.value(value: _addressesCubit),
              BlocProvider.value(value: _authCubit),
              if (widget.exitApp != null) ...[
                BlocProvider(
                    create: (_) => AdminCubit(
                          getIt<AdminOrdersPort>(),
                          access: getIt<AdminAccessPort>(),
                          customers: getIt<AdminCustomersPort>(),
                        )),
                BlocProvider(
                    create: (_) => AdminLowStockCubit(
                          sales: getIt<AdminSalesPort>(),
                          catalog: getIt<AdminCatalogPort>(),
                        )),
              ],
            ],
            child: BlocBuilder<SettingsCubit, SettingsState>(
                buildWhen: (a, b) =>
                    a.themeMode != b.themeMode || a.locale != b.locale,
                builder: (_, s) => MaterialApp.router(
                      title: 'Al Batal Elite',
                      debugShowCheckedModeBanner: false,
                      theme: AppTheme.light(),
                      darkTheme: AppTheme.dark(),
                      themeMode: s.themeMode,
                      locale: s.locale,
                      localizationsDelegates:
                          AppLocalizations.localizationsDelegates,
                      supportedLocales: AppLocalizations.supportedLocales,
                      routerConfig: _router,
                      builder: (context, child) => EnvironmentBanner(
                          child: widget.exitApp != null
                              ? SmokeHarness(
                                  router: _router,
                                  adminCubit: context.read<AdminCubit>(),
                                  lowStockCubit:
                                      context.read<AdminLowStockCubit>(),
                                  exitApp: widget.exitApp,
                                  child: child!)
                              : PushVerificationListener(
                                  navigatorKey: _navigatorKey,
                                  child: child!,
                                )),
                    ))));
  }
}
