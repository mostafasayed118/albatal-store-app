import 'dart:async';

import 'package:al_batal_elite/app.dart';
import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/entities/profile.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/addresses/domain/repositories/address_repository.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/auth/domain/entities/auth_outcome.dart';
import 'package:al_batal_elite/features/auth/domain/repositories/auth_repository.dart';
import 'package:al_batal_elite/features/auth/domain/repositories/order_snapshot_port.dart';
import 'package:al_batal_elite/features/auth/domain/repositories/profile_repository.dart';
import 'package:al_batal_elite/features/onboarding/domain/repositories/onboarding_repository.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/payments/domain/repositories/payment_service.dart';
import 'package:al_batal_elite/features/settings/data/local_settings_repository.dart';
import 'package:al_batal_elite/features/settings/domain/repositories/settings_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_facets.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_page.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/coupon_discount.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/pending_order.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/auth_session_port.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/checkout_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/coupons_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/recent_searches_store.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/recently_viewed_store.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wholesale_price_source.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/wishlist_repository.dart';
import 'package:al_batal_elite/shared/services/analytics_service.dart';
import 'package:al_batal_elite/shared/services/connectivity_gate.dart';
import 'package:al_batal_elite/shared/services/deep_link_service.dart';
import 'package:al_batal_elite/shared/services/notification_service.dart';
import 'package:al_batal_elite/shared/services/push_service.dart';
import 'package:al_batal_elite/shared/services/service_locator.dart';
import 'package:al_batal_elite/shared/services/share_service.dart';
import 'package:al_batal_elite/shared/services/whatsapp_share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/helpers/memory_storefront_persistence.dart';
import '../../test/helpers/noop_share_services.dart';
import '../../test/helpers/test_only_admin_repository.dart';

/// Deterministic, socket-free stand-ins for the composition root. The real
/// [AlBatalApp] and its real cubits/router are used; only the outer adapters
/// are faked, so no flow can open a network connection.

class RecordingAnalyticsSink implements AnalyticsSink {
  final events = <({String name, Map<String, dynamic> props})>[];

  @override
  Future<void> send(String name, Map<String, dynamic> props) async {
    events.add((name: name, props: props));
  }

  @override
  Future<void> sendBatch(
      List<({String name, Map<String, dynamic> props})> batch) async {
    events.addAll(batch);
  }
}

class FakeAuthRepository implements AuthRepository {
  final _changes = StreamController<Authenticated?>.broadcast();
  Authenticated? _signedIn;

  @override
  Stream<Authenticated?> get authStateChanges => _changes.stream;

  @override
  Future<Result<Authenticated?>> checkSession() async => Success(_signedIn);

  @override
  Future<Result<Authenticated>> signIn({
    required String email,
    required String password,
  }) async {
    _signedIn = const Authenticated('u-1');
    _changes.add(_signedIn);
    return Success(_signedIn!);
  }

  @override
  Future<Result<AuthOutcome>> signUp({
    required String email,
    required String password,
    String? fullName,
  }) async =>
      const Success(ConfirmationRequired());

  @override
  Future<Result<void>> signOut() async {
    _signedIn = null;
    _changes.add(null);
    return const Success(null);
  }

  @override
  Future<Result<void>> resetPassword(String email) async => const Success(null);

  @override
  Future<Result<void>> updatePassword(String newPassword) async =>
      const Success(null);

  @override
  Future<Result<void>> completeOAuthCallback(Uri uri) async =>
      const Success(null);

  @override
  Future<Result<void>> deleteAccount({required String email}) async =>
      const Success(null);
}

class FakeProfileRepository implements ProfileRepository {
  final bool isAdmin;

  const FakeProfileRepository({this.isAdmin = false});

  @override
  Future<Result<Profile?>> readProfile(String userId) async => Success(Profile(
        id: userId,
        fullName: 'Mona',
        isAdmin: isAdmin,
      ));

  @override
  Future<Result<void>> upsertProfile(Profile profile) async =>
      const Success(null);
}

/// Two-page catalog with a metered product, mirroring 083's page contract.
class FakeCatalogRepository
    implements
        CatalogRepository,
        CatalogPagingRepository,
        CatalogFacetsRepository {
  static const plain = Product(
    id: 'p-1',
    name: 'Royal Emerald Silk',
    category: 'Silk',
    price: Money.egp(1290),
    imageColor: 0xFF176B57,
    colors: ['Emerald'],
    sizes: ['2m'],
    stock: {'Emerald-2m': 6},
  );

  static const metered = Product(
    id: 'p-2',
    name: 'Golden Cotton Weave',
    category: 'Cotton',
    price: Money.egp(400),
    imageColor: 0xFFD9C6A1,
    colors: ['Gold'],
    sizes: ['1m'],
    stock: {'Gold-1m': 10},
    sellByLength: true,
    minCutMeters: 0.5,
  );

  static const all = [plain, metered];

  @override
  Future<Result<List<Product>>> fetchProducts() async => const Success(all);

  @override
  Future<Result<List<String>>> fetchCategories() async =>
      const Success(['All', 'Silk', 'Cotton']);

  @override
  Future<Result<Product>> fetchProductById(String id) async {
    for (final product in all) {
      if (product.id == id) return Success(product);
    }
    return const Failure(AppError('not found', code: 'not_found'));
  }

  @override
  Product? findProductById(String id) {
    for (final product in all) {
      if (product.id == id) return product;
    }
    return null;
  }

  @override
  Future<Result<List<Product>>> fetchRelated(
    String category, {
    String? excludeId,
    int limit = 8,
  }) async =>
      const Success(<Product>[]);

  @override
  List<String> get defaultCategories => const ['All', 'Silk', 'Cotton'];

  @override
  Future<Result<List<FlashSale>>> getActiveFlashSales() async =>
      const Success(<FlashSale>[]);

  @override
  Future<Result<CatalogPage>> fetchCatalogPage({
    CatalogFilters filters = const CatalogFilters(),
    CatalogCursor? cursor,
    int limit = 24,
  }) async =>
      const Success(CatalogPage(
        products: all,
        hasMore: false,
      ));

  @override
  Future<Result<List<Product>>> fetchProductsByIds(
          Iterable<String> ids) async =>
      Success(ids.map(findProductById).whereType<Product>().toList());

  @override
  Future<Result<List<String>>> fetchSearchSuggestions(
    String query, {
    int limit = 5,
  }) async =>
      const Success(<String>[]);

  @override
  Future<Result<CatalogFacets>> fetchCatalogFacets({
    CatalogFilters filters = const CatalogFilters(),
  }) async =>
      const Success(CatalogFacets(
        minPrice: Money.egp(400),
        maxPrice: Money.egp(1290),
        colors: ['Emerald', 'Gold'],
        categoryCounts: {'Silk': 1, 'Cotton': 1},
        total: 2,
      ));
}

class FakeOrdersRepository implements OrdersRepository {
  final List<Order> _orders;

  FakeOrdersRepository({List<Order>? orders})
      : _orders = orders ?? seededOrders;

  /// Deterministic shipped + cancellable orders used by integration flows.
  static List<Order> get seededOrders => [
        Order(
          id: 'ORD-PENDING',
          items: const [],
          subtotal: const Money.egp(100),
          shipping: Money.zero,
          total: const Money.egp(100),
          status: OrderStatus.pending,
          placedAt: DateTime.utc(2026, 11, 16),
          paymentMethod: 'cod',
        ),
        Order(
          id: 'ORD-SHIPPED',
          items: const [],
          subtotal: const Money.egp(200),
          shipping: Money.zero,
          total: const Money.egp(200),
          status: OrderStatus.shipped,
          placedAt: DateTime.utc(2026, 11, 15),
          paymentMethod: 'cod',
          carrier: 'Aramex',
          trackingNumber: 'AWB-123',
        ),
      ];

  @override
  Future<Result<List<Order>>> readOrders() async => Success(List.of(_orders));

  @override
  Future<Result<Order>> readOrderById(String orderId) async {
    for (final order in _orders) {
      if (order.id == orderId) return Success(order);
    }
    return const Failure(AppError('not found'));
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async {
    final index = _orders.indexWhere((order) => order.id == orderId);
    if (index < 0) return const Failure(AppError('not found'));
    final order = _orders[index];
    if (order.status != OrderStatus.pending) {
      return const Failure(
          AppError('not cancellable', code: 'order_not_cancellable'));
    }
    _orders[index] = order.copyWith(status: OrderStatus.cancelled);
    return const Success(null);
  }
}

class FakeAddressRepository implements AddressRepository {
  final List<Address> addresses;

  FakeAddressRepository(this.addresses);

  @override
  Future<Result<List<Address>>> read() async => Success(List.of(addresses));

  @override
  Future<Result<void>> save(List<Address> addresses) async =>
      const Success(null);
}

class FakeAuthSession implements AuthSessionPort {
  const FakeAuthSession();
  @override
  String? currentUserEmail() => 'mona@example.com';
}

class FakeCouponsRepository implements CouponsRepository {
  const FakeCouponsRepository();
  @override
  Future<Result<CouponDiscount>> validate(String code) async => const Failure(
      AppError('coupons unavailable', code: 'coupon_unavailable'));
}

class FakeCheckoutRepository implements CheckoutRepository {
  @override
  Future<Result<PendingOrder>> placeOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required Address? address,
    String? couponCode,
    String? idempotencyKey,
  }) async =>
      Success(PendingOrder(
        orderId: 'ORD-NEW',
        subtotal: const Money.egp(1290),
        shipping: const Money.egp(50),
        total: const Money.egp(1340),
        expiresAt: DateTime.utc(2030),
      ));
}

class FakePaymentService implements PaymentService {
  @override
  Future<PaymentResult> initiatePayment({
    required Money amount,
    required PaymentMethod method,
    required String orderId,
    required String customerEmail,
  }) async =>
      const PaymentPending(checkoutUrl: 'about:blank');

  @override
  Future<PaymentResult> confirmCodPayment({required String orderId}) async =>
      const PaymentSuccess(transactionId: 'COD-OK', amount: Money(1340));

  @override
  Future<PaymentResult> setOrderPaymentMethod({
    required String orderId,
    required String method,
  }) async =>
      const PaymentSuccess(transactionId: 'METHOD-OK', amount: Money(1340));

  @override
  Stream<PaymentResult> watchPaymentStatus(String orderId) =>
      const Stream<PaymentResult>.empty();

  @override
  Future<InstapayInitiation> initiateInstapayPayment({
    required String orderId,
  }) async =>
      const InstapayUnavailable(message: 'not used');

  @override
  Future<PaymentResult> submitInstapayProof({
    required String orderId,
    required List<int> proofBytes,
    required String fileExt,
    String? reference,
  }) async =>
      const PaymentFailed(message: 'not used');
}

class EmptyWholesale implements WholesalePriceSource {
  @override
  Future<Map<String, Money>> fetchWholesalePrices(Iterable<String> ids) async =>
      const {};
}

class EmptySnapshots implements OrderSnapshotPort {
  @override
  Future<void> clearOrderSnapshots() async {}
}

class MemorySearches implements RecentSearchesStore {
  final _items = <String>[];
  @override
  List<String> load() => List.of(_items);
  @override
  void record(String query) {
    _items
      ..removeWhere((q) => q.toLowerCase() == query.toLowerCase())
      ..insert(0, query);
  }

  @override
  void clear() => _items.clear();
}

class MemoryViewed implements RecentlyViewedStore {
  final _items = <Product>[];
  @override
  List<Product> load() => List.of(_items);
  @override
  void record(Product product) {
    _items
      ..removeWhere((p) => p.id == product.id)
      ..insert(0, product);
  }

  @override
  void clear() => _items.clear();
}

class CompletedOnboarding implements OnboardingRepository {
  @override
  Future<Result<bool>> hasCompleted() async => const Success(true);
  @override
  Future<Result<void>> complete() async => const Success(null);
}

class EmptyDeepLinks implements DeepLinkService {
  @override
  Stream<Uri> incoming() => const Stream<Uri>.empty();
}

class NoPush implements PushService {
  @override
  Future<void> init() async {}
  @override
  Future<void> login(String userId) async {}
  @override
  Future<void> logout() async {}
  @override
  Future<void> requestPermission() async {}
  @override
  String? get subscriptionId => null;
  @override
  Future<void> addSubscriptionObserver(
      void Function(String? id) listener) async {}
  @override
  void removeSubscriptionObserver(void Function(String? id) listener) {}
}

/// Taps a shell destination on either the phone NavigationBar or the
/// tablet NavigationRail (the surface size is pinned, but desktop runners
/// can still flip the breakpoint).
Future<void> tapNav(WidgetTester tester, String label) async {
  var finder = find.widgetWithText(NavigationDestination, label);
  if (finder.evaluate().isEmpty) {
    finder = find.widgetWithText(NavigationRailDestination, label);
  }
  expect(finder, findsOneWidget, reason: 'nav destination $label');
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Pops top-level routes (product/checkout) until a shell destination is
/// visible again. Product detail is a top-level GoRoute outside the shell.
Future<void> backToShell(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    if (find.byType(NavigationDestination).evaluate().isNotEmpty ||
        find.byType(NavigationRailDestination).evaluate().isNotEmpty) {
      return;
    }
    final back = find.byIcon(Icons.arrow_back);
    if (back.evaluate().isEmpty) return;
    await tester.tap(back.first);
    await tester.pumpAndSettle();
  }
}

/// Signs in through the real SignInPage against the fake auth repository.
/// Leaves the app on the authenticated profile.
Future<void> signInThroughUi(WidgetTester tester, {bool arabic = false}) async {
  final profileLabel = arabic ? 'الحساب' : 'Profile';
  final signInLabel = arabic ? 'تسجيل الدخول' : 'Sign In';
  await tapNav(tester, profileLabel);
  await tester.tap(find.text(signInLabel).first);
  await tester.pumpAndSettle();
  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2), reason: 'email + password fields');
  await tester.enterText(fields.at(0), 'mona@example.com');
  await tester.enterText(fields.at(1), 'password123');
  await tester.tap(find.text(signInLabel).first);
  await tester.pumpAndSettle();
  await tapNav(tester, profileLabel);
}

/// Registers the socket-free composition and pumps the real [AlBatalApp].
Future<void> pumpRealApp(
  WidgetTester tester, {
  Locale? locale,
  String? themeMode,
  List<Order>? orders,
  List<Address>? addresses,
  bool isAdmin = false,
  MemoryStorefrontPersistence? persistence,
  Widget Function(Widget child)? wrap,
  Size? viewSize,
}) async {
  await getIt.reset();
  tester.view.physicalSize = viewSize ?? const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    if (locale?.languageCode == 'ar') 'locale': 'ar',
    if (themeMode != null) 'theme_mode': themeMode,
  });
  final prefs = await SharedPreferences.getInstance();
  final store = persistence ?? MemoryStorefrontPersistence();
  final auth = FakeAuthRepository();
  final analytics = AnalyticsService(sink: RecordingAnalyticsSink());

  getIt
    ..registerSingleton<SharedPreferences>(prefs)
    ..registerSingleton<CartRepository>(store)
    ..registerSingleton<WishlistRepository>(store)
    ..registerSingleton<OrdersRepository>(FakeOrdersRepository(orders: orders))
    ..registerSingleton<CatalogRepository>(FakeCatalogRepository())
    ..registerSingleton<AuthRepository>(auth)
    ..registerSingleton<ProfileRepository>(
        FakeProfileRepository(isAdmin: isAdmin))
    ..registerSingleton<AddressRepository>(
        FakeAddressRepository(addresses ?? const []))
    ..registerSingleton<CheckoutRepository>(FakeCheckoutRepository())
    ..registerSingleton<AuthSessionPort>(const FakeAuthSession())
    ..registerSingleton<CouponsRepository>(const FakeCouponsRepository())
    ..registerSingleton<PaymentService>(FakePaymentService())
    ..registerSingleton<AnalyticsService>(analytics)
    ..registerSingleton<DeepLinkService>(EmptyDeepLinks())
    ..registerSingleton<PushService>(NoPush())
    ..registerSingleton<NotificationService>(const NoOpNotificationService())
    ..registerSingleton<ShareService>(const NoOpShareService())
    ..registerSingleton<WhatsAppShareService>(const NoOpWhatsAppShareService())
    ..registerSingleton<ConnectivityGate>(ConnectivityGate())
    ..registerSingleton<SettingsRepository>(LocalSettingsRepository(prefs,
        deviceLanguageCode: locale?.languageCode ?? 'en'))
    ..registerSingleton<WholesalePriceSource>(EmptyWholesale())
    ..registerSingleton<OrderSnapshotPort>(EmptySnapshots())
    ..registerSingleton<RecentSearchesStore>(MemorySearches())
    ..registerSingleton<RecentlyViewedStore>(MemoryViewed())
    ..registerSingleton<OnboardingRepository>(CompletedOnboarding())
    ..registerSingleton<AdminRepository>(TestOnlyAdminRepository());

  await tester
      .pumpWidget(wrap == null ? const AlBatalApp() : wrap(const AlBatalApp()));
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  // Splash hands off to /home on a timer; advance the fake clock until the
  // shell is mounted so flows never assert against the splash screen.
  for (var i = 0;
      i < 20 &&
          find.byType(NavigationDestination).evaluate().isEmpty &&
          find.byType(NavigationRailDestination).evaluate().isEmpty;
      i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}
