import 'dart:ui' show PlatformDispatcher;

import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/addresses/data/local_address_repository.dart';
import '../../features/addresses/domain/repositories/address_repository.dart';
import '../../features/admin/data/admin_instapay_store.dart';
import '../../features/admin/data/admin_refund_reviews_store.dart';
import '../../features/admin/data/supabase_admin_repository.dart';
import '../../features/admin/domain/repositories/admin_catalog_port.dart';
import '../../features/admin/domain/repositories/admin_collections_port.dart';
import '../../features/admin/domain/repositories/admin_coupons_port.dart';
import '../../features/admin/domain/repositories/admin_customers_port.dart';
import '../../features/admin/domain/repositories/admin_instapay_port.dart';
import '../../features/admin/domain/repositories/admin_orders_port.dart';
import '../../features/admin/domain/repositories/admin_refund_reviews_port.dart';
import '../../features/admin/domain/repositories/admin_repository.dart';
import '../../features/admin/domain/repositories/admin_reviews_port.dart';
import '../../features/admin/domain/repositories/admin_sales_port.dart';
import '../../features/admin/domain/repositories/admin_wholesale_prices_port.dart';
import '../../features/auth/data/supabase_auth_repository.dart';
import '../../features/auth/data/supabase_auth_session_port.dart';
import '../../features/auth/data/supabase_profile_repository.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/domain/repositories/order_snapshot_port.dart';
import '../../features/auth/domain/repositories/profile_repository.dart';
import '../../features/onboarding/data/local_onboarding_repository.dart';
import '../../features/onboarding/domain/repositories/onboarding_repository.dart';
import '../../features/payments/data/paymob_payment_service.dart';
import '../../features/payments/domain/repositories/payment_service.dart';
import '../../features/settings/data/local_settings_repository.dart';
import '../../features/settings/data/notification_prefs_store.dart';
import '../../features/settings/domain/repositories/settings_repository.dart';
import '../../features/storefront/data/back_in_stock_alert_store.dart';
import '../../features/storefront/data/checkout_service.dart';
import '../../features/storefront/data/local_cart_repository.dart';
import '../../features/storefront/data/local_wishlist_repository.dart';
import '../../features/storefront/data/recent_searches_store.dart';
import '../../features/storefront/data/recently_viewed_store.dart';
import '../../features/storefront/data/storefront_persistence.dart';
import '../../features/storefront/data/supabase_catalog_repository.dart';
import '../../features/storefront/data/supabase_collections_repository.dart';
import '../../features/storefront/data/supabase_coupons_repository.dart';
import '../../features/storefront/data/supabase_orders_repository.dart';
import '../../features/storefront/data/supabase_reviews_repository.dart';
import '../../features/storefront/data/supabase_wishlist_repository.dart';
import '../../features/storefront/data/supabase_wishlist_sync_remote.dart';
import '../../features/storefront/data/wholesale_price_store.dart';
import '../../features/storefront/domain/repositories/auth_session_port.dart';
import '../../features/storefront/domain/repositories/cart_repository.dart';
import '../../features/storefront/domain/repositories/catalog_repository.dart';
import '../../features/storefront/domain/repositories/checkout_repository.dart';
import '../../features/storefront/domain/repositories/collections_port.dart';
import '../../features/storefront/domain/repositories/coupons_repository.dart';
import '../../features/storefront/domain/repositories/idempotency_store.dart';
import '../../features/storefront/domain/repositories/orders_repository.dart';
import '../../features/storefront/domain/repositories/recent_searches_store.dart';
import '../../features/storefront/domain/repositories/recently_viewed_store.dart';
import '../../features/storefront/domain/repositories/reviews_repository.dart';
import '../../features/storefront/domain/repositories/wholesale_price_source.dart';
import '../../features/storefront/domain/repositories/wishlist_repository.dart';
import '../../features/storefront/domain/usecases/place_checkout_order_usecase.dart';
import '../../features/support/data/local_support_repository.dart';
import '../../features/support/domain/repositories/support_repository.dart';
import '../../shared/services/crash_reporting_service.dart';
import '../../shared/services/env_config.dart';
import '../../shared/services/sentry_crash_reporting_service.dart';
import 'analytics_service.dart';
import 'biometric_service.dart';
import 'connectivity_gate.dart';
import 'deep_link_service.dart';
import 'image_compressor.dart';
import 'notification_service.dart';
import 'oauth_service.dart';
import 'push_service.dart';
import 'remote_config_service.dart';
import 'secure_store.dart';
import 'share_service.dart';
import 'storage_service.dart';
import 'supabase_config.dart';
import 'whatsapp_share_service.dart';

final getIt = GetIt.instance;

/// Configure the dependency-injection container.
///
/// All repositories and services are registered as lazy singletons so
/// they're created once on first access and shared thereafter. Cubits
/// are NOT registered here — with ONE exception owned by the app shell
/// (P2-25): `app.dart` creates the app-scoped `RecentlyViewedCubit` in
/// its `initState` and registers that instance in GetIt there, because
/// the details route builder (`route_pages.dart`) hands its `record`
/// callback to `ProductDetailsCubit` through an `isRegistered` probe.
/// Every other cubit lives in the widget tree: truly app-scoped ones
/// (auth/cart/wishlist/…) via `app.dart`'s `MultiBlocProvider`,
/// route-scoped ones per-route via [BlocProvider] in route builders
/// (per INSTRUCTIONS.md §B.3 and the GetIt convention of keeping
/// stateful objects out of the DI container unless truly app-scoped).
Future<void> configureDependencies() async {
  final preferences = await SharedPreferences.getInstance();
  getIt
    ..registerSingleton<SharedPreferences>(preferences)
    // One shared Supabase client for every data-layer repository —
    // constructors take it as a required parameter (no hidden
    // `Supabase.instance.client` fallback).
    ..registerSingleton<SupabaseClient>(SupabaseConfig.client)
    // Encrypted at-rest store for PII (address book, order snapshots)
    // and the Supabase session — one shared instance so the auth wipe
    // and the repos observe the same on-device store.
    ..registerLazySingleton<SecureStore>(() => FlutterSecureStore())
    ..registerLazySingleton<SettingsRepository>(() => LocalSettingsRepository(
          getIt<SharedPreferences>(),
          // Composition root owns the platform read; the repository stays
          // framework-free and tests can inject a deterministic code.
          deviceLanguageCode: PlatformDispatcher.instance.locale.languageCode,
        ))
    ..registerLazySingleton<OnboardingRepository>(
        () => LocalOnboardingRepository(getIt<SharedPreferences>()))
    ..registerLazySingleton<LocalAddressRepository>(() =>
        LocalAddressRepository(getIt<SharedPreferences>(),
            secureStore: getIt<SecureStore>()))
    // One shared instance behind both registrations: the auth wipe and
    // the address book must observe the same on-device store.
    ..registerLazySingleton<AddressRepository>(
        () => getIt<LocalAddressRepository>())
    ..registerLazySingleton<AdminRepository>(
        () => SupabaseAdminRepository(client: getIt<SupabaseClient>()))
    // Narrow admin ports (audit Top-5 #5 ISP): single-concern pages depend
    // on these, not the ~20-method facade. One shared instance behind all
    // registrations — the facade implements every narrow port, so this is
    // a typed view, not a second repository.
    ..registerLazySingleton<AdminReviewsPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminCouponsPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminCustomersPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminSalesPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminOrdersPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminCatalogPort>(() => getIt<AdminRepository>())
    ..registerLazySingleton<AdminWholesalePricesPort>(
        () => getIt<AdminRepository>())
    ..registerLazySingleton<AdminCollectionsPort>(
        () => getIt<AdminRepository>())
    // InstaPay proof review (082 + `instapay-review`) is a separate store:
    // the queue joins tables the facade's narrow ports never touch, and the
    // write goes through an edge function instead of PostgREST.
    ..registerLazySingleton<AdminInstapayPort>(
        () => SupabaseAdminInstapay(client: getIt<SupabaseClient>()))
    // Paymob refund-review queue (098 corrections): separate store,
    // same pattern as the InstaPay queue above.
    ..registerLazySingleton<AdminRefundReviewsPort>(
        () => SupabaseAdminRefundReviews(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<AuthRepository>(
        () => SupabaseAuthRepository(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<ProfileRepository>(
        () => SupabaseProfileRepository(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<PaymentService>(
        () => PaymobPaymentService(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<CheckoutRepository>(() => CheckoutService(
        client: getIt<SupabaseClient>(),
        remoteConfig: getIt<RemoteConfigService>(),
        // Wave 1 (AUD-002): fresh flash sales at order time so the
        // submitted estimates mirror the server selection. Correction
        // 4: a failed fetch THROWS (code only, no server text) so
        // CheckoutService can fail closed instead of silently
        // submitting a no-flash estimate.
        flashSalesFetcher: () async {
          final result = await getIt<CatalogRepository>().getActiveFlashSales();
          return result.when(
            success: (sales) => sales,
            failure: (error) =>
                throw StateError('flash_sales_unavailable:${error.code}'),
          );
        }))
    ..registerLazySingleton<SupportRepository>(
        () => const LocalSupportRepository())
    ..registerLazySingleton<LocalStorefrontPersistence>(() =>
        LocalStorefrontPersistence(getIt<SharedPreferences>(),
            secureStore: getIt<SecureStore>()))
    // Auth snapshot wipe (audit S9) via the domain port — the cubit
    // never sees the concrete persistence class.
    ..registerLazySingleton<OrderSnapshotPort>(
        () => getIt<LocalStorefrontPersistence>())
    // Checkout idempotency persistence + orchestration: the cubit and
    // page resolve these ports, never SharedPreferences directly.
    ..registerLazySingleton<IdempotencyStore>(
        () => getIt<LocalStorefrontPersistence>())
    ..registerLazySingleton<PlaceCheckoutOrderUseCase>(
        () => PlaceCheckoutOrderUseCase(
              checkoutRepository: getIt<CheckoutRepository>(),
              idempotencyStore: getIt<IdempotencyStore>(),
            ))
    // Customer email for the payment handoff without Supabase imports
    // in the presentation layer.
    ..registerLazySingleton<AuthSessionPort>(
        () => SupabaseAuthSessionPort(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<CartRepository>(
        () => LocalCartRepository(getIt<LocalStorefrontPersistence>()))
    // Wishlist sync (Batch 3 #6, migration 075): decorator over the local
    // repository. Guests behave exactly as before (local only); signed-in
    // users union-merge through `sync_wishlist` with local fallback.
    ..registerLazySingleton<WishlistRepository>(() =>
        SupabaseWishlistRepository(
          local: LocalWishlistRepository(getIt<LocalStorefrontPersistence>()),
          remote: SupabaseWishlistSyncRemote(client: getIt<SupabaseClient>()),
          session: getIt<AuthSessionPort>(),
        ))
    // Server-backed orders in ALL builds: checkout creates orders
    // server-side via the `create_checkout_order` RPC (CheckoutService
    // is registered unconditionally above), so the orders list must
    // read from the server too. A local fallback here made debug
    // builds show a permanently empty orders screen (live-found
    // 2026-09-03).
    ..registerLazySingleton<OrdersRepository>(
        () => SupabaseOrdersRepository(client: getIt<SupabaseClient>()))
    // Catalog split (P1-06): one facade instance serves all three
    // capability interfaces so the shared in-memory cache stays coherent.
    ..registerLazySingleton<SupabaseCatalogRepository>(
        () => SupabaseCatalogRepository(
              client: getIt<SupabaseClient>(),
              preferences: getIt<SharedPreferences>(),
              // P2-33: pass the registered singleton (same instance the
              // collections port receives below) instead of letting the
              // repository build its own StorageService fallback.
              storageService: getIt<StorageService>(),
            ))
    ..registerLazySingleton<CatalogRepository>(
        () => getIt<SupabaseCatalogRepository>())
    ..registerLazySingleton<CatalogPagingRepository>(
        () => getIt<SupabaseCatalogRepository>())
    ..registerLazySingleton<CatalogFacetsRepository>(
        () => getIt<SupabaseCatalogRepository>())
    // Curated collections (migration 092): one nested read serves the
    // home rails; the collection page reuses the same port.
    ..registerLazySingleton<CollectionsPort>(
        () => SupabaseCollectionsRepository(
              client: getIt<SupabaseClient>(),
              storageService: getIt<StorageService>(),
            ))
    // Composition root (audit P1): the Supabase client is injected —
    // never resolved via the global inside the data/service layer.
    ..registerLazySingleton<StorageService>(
        () => StorageService(client: getIt<SupabaseClient>()))
    // Two-layer offline signal (B1+B2): interface flap + reachability truth.
    // App-scoped and stateless — widgets observe via their own cubits.
    ..registerLazySingleton<ConnectivityGate>(() => ConnectivityGate())
    // Crash reporting: Use Sentry when DSN is configured, NoOp otherwise.
    ..registerLazySingleton<CrashReportingService>(() {
      if (EnvConfig.sentryDsn.isNotEmpty) {
        return SentryCrashReportingService();
      }
      return const NoOpCrashReportingService();
    })
    // Upload-image compression (feature-batch §4). Fail-open by design:
    // an unavailable plugin returns the original bytes.
    ..registerLazySingleton<ImageCompressor>(
        () => const FlutterImageCompressor())
    // §5/§14: the generic share-sheet sink — §5 product share and §14
    // admin CSV export both route through it.
    ..registerLazySingleton<ShareService>(() => const SharePlusShareService())
    // #13: WhatsApp-first product share (wa.me universal link).
    ..registerLazySingleton<ExternalLinkLauncher>(
        () => const UrlLauncherExternalLinkLauncher())
    ..registerLazySingleton<WhatsAppShareService>(
        () => WaMeWhatsAppShareService(getIt<ExternalLinkLauncher>()))
    // §5: inbound deep links (initial + warm events).
    ..registerLazySingleton<DeepLinkService>(() => AppLinksDeepLinkService())
    // §7: persisted recent catalog searches.
    ..registerLazySingleton<RecentSearchesStore>(
        () => PrefsRecentSearchesStore(getIt<SharedPreferences>()))
    // #3: persisted recently-viewed product snapshots (home strip).
    ..registerLazySingleton<RecentlyViewedStore>(
        () => PrefsRecentlyViewedStore(getIt<SharedPreferences>()))
    // §8/§9: coupon validation + customer reviews.
    ..registerLazySingleton<CouponsRepository>(
        () => SupabaseCouponsRepository(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<ReviewsRepository>(
        () => SupabaseReviewsRepository(client: getIt<SupabaseClient>()))
    // B2B (078): wholesale price-list reader — RLS-gated server-side;
    // the client only queries it for wholesale-member sessions.
    ..registerLazySingleton<WholesalePriceSource>(
        () => SupabaseWholesalePriceSource(getIt<SupabaseClient>()))
    // §11: first-party funnel analytics (fail-silent).
    ..registerLazySingleton<AnalyticsService>(() => AnalyticsService(
        sink: SupabaseAnalyticsSink(client: getIt<SupabaseClient>())))
    // §12: local order-status notifications + push scaffold (both
    // fail-silent; push stays a no-op without ONESIGNAL_APP_ID).
    ..registerLazySingleton<NotificationPrefsStore>(
        () => PrefsNotificationStore(getIt<SharedPreferences>()))
    ..registerLazySingleton<NotificationService>(
        () => LocalNotificationService(prefs: getIt<NotificationPrefsStore>()))
    // Task #5: per-product back-in-stock alert opt-ins (client-side).
    ..registerLazySingleton<BackInStockAlertStore>(
        () => PrefsBackInStockAlertStore(getIt<SharedPreferences>()))
    ..registerLazySingleton<PushService>(() => OneSignalPushService())
    // §15: OAuth sign-in + biometric app lock (both fail-soft).
    ..registerLazySingleton<OAuthService>(
        () => SupabaseOAuthService(client: getIt<SupabaseClient>()))
    ..registerLazySingleton<BiometricService>(() => LocalBiometricService())
    ..registerLazySingleton<AppLockPrefsStore>(
        () => PrefsAppLockStore(getIt<SharedPreferences>()))
    // §13: remote config (defaults + TTL cache; advisory only).
    ..registerLazySingleton<RemoteConfigService>(() => RemoteConfigService(
        fetcher: SupabaseRemoteConfigFetcher(client: getIt<SupabaseClient>())));
}
