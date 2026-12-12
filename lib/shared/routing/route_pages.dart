import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import '../../core/entities/money.dart';

import '../../features/addresses/presentation/pages/addresses_page.dart';
import '../../features/admin/domain/repositories/admin_catalog_port.dart';
import '../../features/admin/domain/repositories/admin_collections_port.dart';
import '../../features/admin/domain/repositories/admin_coupons_port.dart';
import '../../features/admin/domain/repositories/admin_customers_port.dart';
import '../../features/admin/domain/repositories/admin_instapay_port.dart';
import '../../features/admin/domain/repositories/admin_refund_reviews_port.dart';
import '../../features/admin/domain/repositories/admin_repository.dart';
import '../../features/admin/domain/repositories/admin_reviews_port.dart';
import '../../features/admin/domain/repositories/admin_sales_port.dart';
import '../../features/admin/domain/repositories/admin_wholesale_prices_port.dart';
import '../../features/admin/presentation/pages/admin_catalog_page.dart';
import '../../features/admin/presentation/pages/admin_categories_page.dart';
import '../../features/admin/presentation/pages/admin_collections_page.dart';
import '../../features/admin/presentation/pages/admin_coupons_page.dart';
import '../../features/admin/presentation/pages/admin_customers_page.dart';
import '../../features/admin/presentation/pages/admin_dashboard_page.dart';
import '../../features/admin/presentation/pages/admin_image_manager_page.dart';
import '../../features/admin/presentation/pages/admin_instapay_reviews_page.dart';
import '../../features/admin/presentation/pages/admin_inventory_page.dart';
import '../../features/admin/presentation/pages/admin_order_detail_page.dart';
import '../../features/admin/presentation/pages/admin_orders_page.dart';
import '../../features/admin/presentation/pages/admin_product_edit_page.dart';
import '../../features/admin/presentation/pages/admin_products_page.dart';
import '../../features/admin/presentation/pages/admin_refund_reviews_page.dart';
import '../../features/admin/presentation/pages/admin_reviews_page.dart';
import '../../features/admin/presentation/pages/admin_sales_dashboard_page.dart';
import '../../features/admin/presentation/pages/admin_variant_editor_page.dart';
import '../../features/admin/presentation/pages/admin_wholesale_prices_page.dart';
import '../../features/admin/presentation/widgets/admin_shell.dart';
import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/profile_page.dart';
import '../../features/auth/presentation/pages/reset_password_page.dart';
import '../../features/auth/presentation/pages/sign_in_page.dart';
import '../../features/auth/presentation/pages/sign_up_page.dart';
import '../../features/onboarding/presentation/pages/onboarding_page.dart';
import '../../features/onboarding/presentation/pages/splash_page.dart';
import '../../features/payments/domain/repositories/payment_service.dart';
import '../../features/payments/presentation/pages/instapay_instructions_page.dart';
import '../../features/payments/presentation/pages/payment_method_page.dart';
import '../../features/payments/presentation/pages/paymob_checkout_page.dart';
import '../../features/settings/presentation/pages/maintenance_page.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/storefront/domain/pricing/cut_length_pricing.dart';
import '../../features/storefront/domain/repositories/auth_session_port.dart';
import '../../features/storefront/domain/repositories/catalog_repository.dart';
import '../../features/storefront/domain/repositories/checkout_repository.dart';
import '../../features/storefront/domain/repositories/collections_port.dart';
import '../../features/storefront/domain/repositories/coupons_repository.dart';
import '../../features/storefront/domain/repositories/orders_repository.dart';
import '../../features/storefront/domain/repositories/recently_viewed_store.dart';
import '../../features/storefront/domain/repositories/reviews_repository.dart';
import '../../features/storefront/domain/repositories/wholesale_price_source.dart';
import '../../features/storefront/domain/usecases/place_checkout_order_usecase.dart';
import '../../features/storefront/presentation/cubit/collection_cubit.dart';
import '../../features/storefront/presentation/cubit/order_invoice_loader_cubit.dart';
import '../../features/storefront/presentation/cubit/product_reviews_loader_cubit.dart';
import '../../features/storefront/presentation/cubit/recently_viewed_cubit.dart';
import '../../features/storefront/presentation/pages/cart_page.dart';
import '../../features/storefront/presentation/pages/catalog_page.dart';
import '../../features/storefront/presentation/pages/categories_page.dart';
import '../../features/storefront/presentation/pages/checkout_page.dart';
import '../../features/storefront/presentation/pages/collection_page.dart';
import '../../features/storefront/presentation/pages/customer_invoice_page.dart';
import '../../features/storefront/presentation/pages/details_page.dart';
import '../../features/storefront/presentation/pages/home_page.dart';
import '../../features/storefront/presentation/pages/order_success_page.dart';
import '../../features/storefront/presentation/pages/orders_page.dart';
import '../../features/storefront/presentation/pages/reviews_page.dart';
import '../../features/storefront/presentation/pages/wishlist_page.dart';
import '../../features/support/domain/repositories/support_repository.dart';
import '../../features/support/presentation/cubit/support_cubit.dart';
import '../../features/support/presentation/pages/support_pages.dart';
import '../components/app_shell.dart';
import '../services/analytics_service.dart';
import '../services/connectivity_gate.dart';
import '../services/image_compressor.dart';
import '../services/notification_service.dart';
import '../services/oauth_service.dart';
import '../services/remote_config_service.dart';
import '../services/service_locator.dart';
import '../services/share_service.dart';
import '../services/storage_service.dart';
import '../services/whatsapp_share_service.dart';
import '../settings_account_adapter.dart';
import 'payment_route_args.dart';

/// Page construction for the route table (audit 2026-09-21, P2): the
/// composition-root logic — service location, `getIt.isRegistered`
/// pre-DI test affordances, and argument parsing — lives HERE, so
/// `app_router.dart` is a scannable path table. One static factory per
/// route; bodies are verbatim moves from the old inline builders.
abstract final class RoutePages {
  static Widget splash() => SplashPage(
        // §13 remote config is resolved at the composition root; the
        // fail-soft probe keeps tests (which pump pre-DI) advisory-only.
        remoteConfig: getIt.isRegistered<RemoteConfigService>()
            ? getIt<RemoteConfigService>()
            : null,
      );

  static Widget onboarding() => const OnboardingPage();

  static Widget appShell(Widget child) =>
      AppShell(gate: getIt<ConnectivityGate>(), child: child);

  static Widget home() => HomePage(
        // Migration 092 rails are resolved at the composition root; the
        // null keeps pre-DI widget tests that mount HomePage unchanged.
        collectionsRepository: getIt.isRegistered<CollectionsPort>()
            ? getIt<CollectionsPort>()
            : null,
      );

  static Widget categories() => const CategoriesPage();

  static Widget catalog(GoRouterState s) => CatalogPage(
        initialQuery: s.uri.queryParameters['q'],
      );

  static Widget wishlist() => WishlistPage(
        // §5 restock notifications resolved at the composition root;
        // the NoOp keeps pre-DI widget tests silent.
        notificationService: getIt.isRegistered<NotificationService>()
            ? getIt<NotificationService>()
            : const NoOpNotificationService(),
      );

  static Widget cart() => const CartPage();

  static Widget profile() => const ProfilePage();

  static Widget productDetail(GoRouterState s) => DetailsPage(
        id: s.pathParameters['id']!,
        catalogRepository: getIt<CatalogRepository>(),
        gate: getIt<ConnectivityGate>(),
        whatsappShareService: getIt<WhatsAppShareService>(),
        shareService: getIt<ShareService>(),
        reviewsRepository: getIt.isRegistered<ReviewsRepository>()
            ? getIt<ReviewsRepository>()
            : null,
        imageCompressor: getIt.isRegistered<ImageCompressor>()
            ? getIt<ImageCompressor>()
            : null,
        recentlyViewed: getIt.isRegistered<RecentlyViewedStore>()
            ? getIt<RecentlyViewedStore>()
            : null,
        wholesalePrices: getIt.isRegistered<WholesalePriceSource>()
            ? getIt<WholesalePriceSource>()
            : null,
        analytics: getIt.isRegistered<AnalyticsService>()
            ? getIt<AnalyticsService>()
            : null,
        // P2-3: record through the app-scoped cubit (the home strip's
        // source), not only the persistence store it mirrors.
        onViewed: getIt.isRegistered<RecentlyViewedCubit>()
            ? getIt<RecentlyViewedCubit>().record
            : null,
        // P1-18: server-driven checkout capabilities resolved from
        // the app_config snapshot; null keeps the compile-time
        // fallback ladder/flags in pre-DI tests.
        capabilities: getIt.isRegistered<RemoteConfigService>()
            ? ServerCheckoutCapabilities.fromConfigValues(
                getIt<RemoteConfigService>().values)
            : null,
      );

  static Widget collection(GoRouterState s) => BlocProvider(
        create: (_) => CollectionCubit(getIt<CollectionsPort>())
          ..load(s.pathParameters['id']!),
        child: const CollectionPage(),
      );

  static Widget checkout() => CheckoutPage(
        checkoutRepository: getIt<CheckoutRepository>(),
        placeOrder: getIt.isRegistered<PlaceCheckoutOrderUseCase>()
            ? getIt<PlaceCheckoutOrderUseCase>()
            : null,
        authSession: getIt<AuthSessionPort>(),
        couponsRepository: getIt<CouponsRepository>(),
        analytics: getIt<AnalyticsService>(),
      );

  static Widget orderSuccess(GoRouterState s) => OrderSuccessPage(
        orderId: s.extra is String ? s.extra as String : '',
        // §12 local order confirmation resolved at the composition root.
        notificationService: getIt.isRegistered<NotificationService>()
            ? getIt<NotificationService>()
            : const NoOpNotificationService(),
      );

  static Widget orders() => const OrdersPage();

  /// Customer invoice for one placed order (P2-24): the id rides the
  /// path and the loader cubit resolves the owner's order by id — no
  /// object payload crosses the route boundary anymore. The provider is
  /// keyed by id so a same-route id change starts a fresh load.
  static Widget orderInvoice(GoRouterState s) {
    if (!getIt.isRegistered<OrdersRepository>()) return const OrdersPage();
    final orderId = s.pathParameters['id']!;
    return BlocProvider(
      key: ValueKey('order-invoice-$orderId'),
      create: (_) =>
          OrderInvoiceLoaderCubit(getIt<OrdersRepository>())..load(orderId),
      child: const OrderInvoiceLoaderPage(),
    );
  }

  /// Read-only reviews route (P2-24): the product id rides the path and
  /// the loader cubit fetches the approved history by id. Pre-DI probes
  /// without the repository render the empty list (old direct-visit
  /// behavior).
  static Widget reviews(GoRouterState s) {
    if (!getIt.isRegistered<ReviewsRepository>()) {
      return const ReviewsPage(reviews: []);
    }
    final productId = s.pathParameters['productId']!;
    return BlocProvider(
      key: ValueKey('reviews-$productId'),
      create: (_) => ProductReviewsLoaderCubit(getIt<ReviewsRepository>())
        ..load(productId),
      child: const ReviewsLoaderPage(),
    );
  }

  static Widget addresses() => const AddressesPage();

  static Widget settings(BuildContext context) =>
      SettingsPage(accountDeletion: SettingsAccountAdapter(context));

  static Widget signIn() => SignInPage(
        // Composition-root probe (audit 2026-09-13): tests pump the
        // shell without the OAuth bean registered.
        oauthService:
            getIt.isRegistered<OAuthService>() ? getIt<OAuthService>() : null,
      );

  static Widget signUp() => const SignUpPage();

  static Widget forgotPassword() => const ForgotPasswordPage();

  static Widget resetPassword() => const ResetPasswordPage();

  static Widget paymentMethod(GoRouterState s) => PaymentMethodPage(
        // P1-08: typed payload instead of the former untyped map. A
        // payload-less deep link falls back to empty args, which the
        // page blocks on with its missing-order-reference copy.
        args: s.extra is PaymentMethodArgs
            ? s.extra as PaymentMethodArgs
            : const PaymentMethodArgs(
                orderId: '',
                total: Money.zero,
                customerEmail: '',
              ),
        // Composition root resolves the service (audit 2026-09-13:
        // payments getIt x2 closed — verifier must-fix #1).
        paymentService: getIt<PaymentService>(),
      );

  static Widget paymobCheckout(GoRouterState s) => PaymobCheckoutPage(
      checkoutUrl: s.extra is String ? s.extra as String : '');

  /// P1-08: no live cubit crosses the route boundary anymore. The
  /// extra carries typed ids only ([InstapayInstructionsArgs]); the
  /// page builds its own cubit from the composition-root service and
  /// resumes the server session by order id. A payload-less deep link
  /// passes null args and renders the session-missing body.
  static Widget instapayInstructions(GoRouterState s) {
    final extra = s.extra;
    final compressor =
        getIt.isRegistered<ImageCompressor>() ? getIt<ImageCompressor>() : null;
    return InstapayInstructionsPage(
      imageCompressor: compressor,
      args: extra is InstapayInstructionsArgs ? extra : null,
      paymentService: getIt<PaymentService>(),
    );
  }

  static Widget adminDashboard() => const AdminDashboardPage();

  /// Wraps every admin destination in the desktop rail (Stitch 31-46);
  /// narrow layouts get the page unchanged.
  static Widget adminShell(Widget child, String location) =>
      AdminShell(location: location, child: child);

  /// Composition root (audit P1): the only place that resolves
  /// dependencies; the page's own `getIt` lookup is now only a
  /// test-only fallback.
  static Widget adminOrders() =>
      AdminOrdersPage(shareService: getIt<ShareService>());

  /// InstaPay proof review (082): the port also mints the proof preview
  /// URLs, so the page needs it even when a test injects its own cubit.
  static Widget adminInstapay() => AdminInstapayReviewsPage(
        repository: getIt<AdminInstapayPort>(),
      );

  /// Paymob refund-review queue (098): the port is resolved here at
  /// the composition root, mirroring [adminInstapay].
  static Widget adminRefundReviews() => AdminRefundReviewsPage(
        repository: getIt<AdminRefundReviewsPort>(),
      );

  /// Composition root (audit P1): the only place that resolves
  /// dependencies; the page's own `getIt` lookup is now only a
  /// test-only fallback.
  ///
  /// Narrow port (audit Top-5 #5 ISP): the reviews page only moderates,
  /// so it receives [AdminReviewsPort], not the full facade.
  static Widget adminReviews() =>
      AdminReviewsPage(repository: getIt<AdminReviewsPort>());

  static Widget maintenance(GoRouterState state) =>
      MaintenancePage(isUpdate: state.uri.queryParameters['update'] == '1');

  static Widget adminCustomers() =>
      AdminCustomersPage(repository: getIt<AdminCustomersPort>());

  /// Composition root (audit P1): the only place that resolves
  /// dependencies, like every other admin destination.
  static Widget adminCoupons() =>
      AdminCouponsPage(repository: getIt<AdminCouponsPort>());

  static Widget adminCollections() => AdminCollectionsPage(
        repository: getIt<AdminCollectionsPort>(),
        catalogRepository: getIt<AdminCatalogPort>(),
      );

  /// 078 B2B: the same facade instance satisfies both narrow ports
  /// (price-list reads/writes + catalog candidates for the picker).
  static Widget adminWholesalePrices() => AdminWholesalePricesPage(
        repository: getIt<AdminWholesalePricesPort>(),
        catalogRepository: getIt<AdminCatalogPort>(),
        shareService: getIt<ShareService>(),
      );

  static Widget adminOrderDetail(GoRouterState s) =>
      AdminOrderDetailPage(orderId: s.pathParameters['id']!);

  static Widget adminInventory() => const AdminInventoryPage();

  static Widget adminCatalog() => const AdminCatalogPage();

  /// Read-only sales dashboard (#12); repository resolved at the
  /// composition root like every other admin destination.
  static Widget adminSales() =>
      AdminSalesDashboardPage(repository: getIt<AdminSalesPort>());

  static Widget adminProducts() => AdminProductsPage(
        repository: getIt<AdminRepository>(),
        shareService: getIt<ShareService>(),
      );

  static Widget adminProductNew() =>
      AdminProductEditPage(repository: getIt<AdminRepository>());

  static Widget adminProductEdit(GoRouterState s) => AdminProductEditPage(
        productId: s.pathParameters['id']!,
        repository: getIt<AdminRepository>(),
      );

  static Widget adminCategories() => AdminCategoriesPage(
        repository: getIt<AdminRepository>(),
        shareService: getIt<ShareService>(),
      );

  static Widget adminImages(GoRouterState s) => AdminImageManagerPage(
        productId: s.pathParameters['id']!,
        // Composition root (audit P1): the only place that resolves
        // dependencies; pages receive them via constructors.
        repository: getIt<AdminRepository>(),
        storage: getIt<StorageService>(),
        // §4 compression pass on the real upload path (audit 2026-09-13).
        imageCompressor: getIt.isRegistered<ImageCompressor>()
            ? getIt<ImageCompressor>()
            : null,
      );

  static Widget adminVariantEdit(GoRouterState s) => AdminVariantEditorPage(
        productId: s.pathParameters['id']!,
        repository: getIt<AdminRepository>(),
      );

  static Widget support() => BlocProvider(
        // P2-23: the channel read lives in the cubit (MW-4 guardrail);
        // the page only subscribes to its state.
        create: (_) => SupportCubit(getIt<SupportRepository>())..load(),
        child: const SupportPage(),
      );

  static Widget privacyPolicy() => const PrivacyPolicyPage();

  static Widget terms() => const TermsOfServicePage();

  static Widget shippingPolicy() => const ShippingPolicyPage();

  static Widget returnsPolicy() => const ReturnsPolicyPage();
}
