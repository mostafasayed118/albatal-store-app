// Canonical route paths for the app router.
//
// Single source of truth: navigation call sites reference these
// constants instead of raw string literals so a typo fails at compile
// time instead of surfacing as a broken route at runtime.
//
// Route *patterns* (with `:id` segments) stay declared in
// app_router.dart; parametrized destinations go through the static
// factory methods below.
abstract final class Routes {
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const categories = '/categories';
  static const catalog = '/catalog';
  static const wishlist = '/wishlist';
  static const cart = '/cart';
  static const profile = '/profile';
  static const orders = '/profile/orders';
  static const addresses = '/profile/addresses';
  static const settings = '/settings';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const forgotPassword = '/forgot-password';
  static const resetPassword = '/reset-password';
  static const checkout = '/checkout';
  static const paymentMethod = '/payment-method';
  static const paymobCheckout = '/paymob-checkout';
  static const instapayInstructions = '/instapay-instructions';
  static const orderSuccess = '/order-success';
  static const orderInvoice = '/order-invoice';

  static const support = '/support';
  static const terms = '/terms';
  static const shippingPolicy = '/shipping-policy';
  static const returnsPolicy = '/returns-policy';
  static const privacyPolicy = '/privacy-policy';
  static const admin = '/admin';
  static const adminCatalog = '/admin/catalog';
  static const adminProductNew = '/admin/products/new';
  static const adminProducts = '/admin/products';
  static const adminCategories = '/admin/categories';
  static const adminOrders = '/admin/orders';
  // InstaPay proof review queue (migration 082): without this surface a
  // submitted transfer proof could never be approved or rejected.
  static const adminInstapay = '/admin/instapay';
  // Paymob refund-review queue (migration 098): captures that arrived
  // after order expiry need a manual refund decision surface.
  static const adminRefundReviews = '/admin/refund-reviews';
  static const adminInventory = '/admin/inventory';
  // Promo codes (§8): create and activate the coupons checkout redeems.
  static const adminCoupons = '/admin/coupons';
  // Curated collections (migration 092).
  static const adminCollections = '/admin/collections';
  static const adminWholesalePrices = '/admin/wholesale-prices';
  // Feature-batch §9/§14 + §13 surfaces (merged locally with the batch).
  static const adminReviews = '/admin/reviews';
  static const adminCustomers = '/admin/customers';
  // Read-only sales dashboard (#12).
  static const adminSales = '/admin/sales';
  static const maintenance = '/maintenance';
  static const updateRequired = '/maintenance?update=1';

  // ─── Router-declaration patterns (literal `:id` placeholders). Only
  // the router's `path:` arguments reference these — real destinations are
  // always built via the factory methods below (which percent-encode the
  // id; never feed a bare `':id'` through a factory — `Uri.encodeComponent`
  // turns it into `%3Aid`, a static segment that matches nothing).
  // The `/new` create route is declared BEFORE its sibling pattern so
  // GoRouter matches it first. ─────────────────────────────────────────
  static const adminProductEdit = '/admin/products/:id';
  static const adminImages = '/admin/images/:id';
  static const productDetail = '/product/:id';
  static const collectionDetail = '/collection/:id';
  static const adminOrderDetail = '/admin/orders/:id';
  static const adminVariantEdit = '/admin/variants/:id';
  // P2-24: invoice/reviews carry ids in the path (no object `extra`
  // payloads); the loader pages fetch by id.
  static const orderInvoiceDetail = '/order-invoice/:id';
  static const reviewsDetail = '/reviews/:productId';

  /// Product details for [id].
  ///
  /// The id segment is percent-encoded by the builder itself so call sites
  /// can never forget it: the inbound deep-link path (see `app.dart`) feeds
  /// user/externally-controlled ids straight through, and a raw id with a
  /// `/` or `?` would otherwise be re-interpreted as route structure.
  /// Encoding an ordinary UUID is a no-op.
  static String product(String id) => '/product/${Uri.encodeComponent(id)}';

  /// Catalog with an optional search [query] (`/catalog?q=…`).
  ///
  /// Used by the deep-link handler so the query string can never be built
  /// with a stale literal.
  static String catalogWithQuery(String? query) {
    final trimmed = query?.trim() ?? '';
    if (trimmed.isEmpty) return catalog;
    return '$catalog?q=${Uri.encodeComponent(trimmed)}';
  }

  /// Admin product edit page for [id].
  static String adminProduct(String id) =>
      '/admin/products/${Uri.encodeComponent(id)}';

  /// Admin order detail page for [id].
  static String adminOrder(String id) =>
      '/admin/orders/${Uri.encodeComponent(id)}';

  /// Admin variant editor for [id].
  static String adminVariant(String id) =>
      '/admin/variants/${Uri.encodeComponent(id)}';

  /// Admin image manager for [id].
  static String adminImage(String id) =>
      '/admin/images/${Uri.encodeComponent(id)}';

  /// Storefront collection page for [id].
  static String collection(String id) =>
      '/collection/${Uri.encodeComponent(id)}';

  /// Customer invoice for the order [orderId] (P2-24).
  static String orderInvoiceFor(String orderId) =>
      '/order-invoice/${Uri.encodeComponent(orderId)}';

  /// Standalone reviews for [productId] (P2-24).
  static String reviewsFor(String productId) =>
      '/reviews/${Uri.encodeComponent(productId)}';
}
