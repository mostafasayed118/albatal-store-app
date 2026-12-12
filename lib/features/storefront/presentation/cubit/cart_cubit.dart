import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/entities/product.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/extensions/iterable_x.dart';
import '../../../../shared/services/analytics_service.dart';
import '../../../../shared/services/logger.dart';
import '../../../../shared/services/remote_config_service.dart';
import '../../domain/entities/flash_sale.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../../domain/repositories/cart_repository.dart';
import '../../domain/repositories/wholesale_price_source.dart';

enum CartStatus { initial, loading, ready, error }

final class CartState extends Equatable {
  const CartState(
    this.items, {
    this.status = CartStatus.initial,
    this.isPremiumMember = false,
    this.tiers = kWholesaleTiers,
    this.flashDiscounts = const {},
  });

  final List<CartItem> items;
  final CartStatus status;

  /// Wholesale ladder estimates price off (P1-18 parity): the
  /// server-driven [ServerCheckoutCapabilities.tiers] once the
  /// remote-config snapshot has landed, the compile-time fallback
  /// ladder before that. Kept in state so [subtotal] and the cart
  /// tiles reprice together when the snapshot arrives.
  final List<WholesaleTier> tiers;

  /// Whether the signed-in customer is a premium member (mirrored from
  /// AuthCubit — see [CartCubit.setPremiumMember]). Drives the shipping
  /// ESTIMATE and local order snapshots only: the authoritative perk is
  /// applied server-side in create_checkout_order (migration 047), so a
  /// stale flag here can never change what is actually charged.
  final bool isPremiumMember;

  /// Active flash discount percent per product id (Wave 1, AUD-002):
  /// resolved from the catalog's live flash sales by [CartCubit] with
  /// the same deterministic selection the server applies at checkout,
  /// so cart estimates mirror the charged totals. Empty = no flash.
  final Map<String, int> flashDiscounts;

  /// Display estimate: metered lines use the tier-aware metered total,
  /// flash applies on the resolved base (never on samples), and sample
  /// lines are zero — the server totals stay authoritative.
  Money get subtotal => items.fold(
      Money.zero,
      (value, item) =>
          value +
          item.effectiveLineTotalWithTiers(tiers,
              flashPct: flashDiscounts[item.product.id] ?? 0));

  /// Shipping estimate. Zero for premium members, matching the server's
  /// free-shipping perk (migration 047); the checkout page carries the
  /// estimate disclaimer and the server-confirmed totals are what charge.
  Money get shipping =>
      items.isEmpty || isPremiumMember ? Money.zero : const Money.egp(75);
  Money get total => subtotal + shipping;
  int get count => items.fold(0, (value, item) => value + item.quantity);

  CartState copyWith({
    List<CartItem>? items,
    CartStatus? status,
    bool? isPremiumMember,
    List<WholesaleTier>? tiers,
    Map<String, int>? flashDiscounts,
  }) =>
      CartState(
        items ?? this.items,
        status: status ?? this.status,
        isPremiumMember: isPremiumMember ?? this.isPremiumMember,
        tiers: tiers ?? this.tiers,
        flashDiscounts: flashDiscounts ?? this.flashDiscounts,
      );

  @override
  List<Object?> get props =>
      [items, status, isPremiumMember, tiers, flashDiscounts];
}

final class CartCubit extends Cubit<CartState> {
  CartCubit(
    this._repository, {
    ProductLookup? productLookup,
    this.productBatchLookup,
    this.wholesalePrices,
    AnalyticsService? analytics,
    RemoteConfigService? remoteConfig,
    List<FlashSale> Function()? flashSalesProvider,
  })  : _productLookup = productLookup,
        _analytics = analytics,
        _remoteConfig = remoteConfig,
        _flashSalesProvider = flashSalesProvider,
        super(const CartState([]));

  final CartRepository _repository;

  /// Server-driven ladder source (P1-18 parity): every [emit]
  /// re-resolves [ServerCheckoutCapabilities.tiers] from the latest
  /// `app_config` snapshot, so estimates reprice as soon as the
  /// splash fetch lands — no explicit refresh wiring needed. Null
  /// (tests, pre-DI) keeps the compile-time fallback ladder.
  final RemoteConfigService? _remoteConfig;

  /// Live flash-sale source (Wave 1, AUD-002): the composition root
  /// supplies the catalog cubit's current sales, re-resolved on every
  /// [emit] exactly like the tier ladder above, so cart estimates pick
  /// up (and drop) flash discounts as the server list changes. Null
  /// (tests, pre-DI) keeps flash at 0 — the pre-Wave-1 estimate.
  final List<FlashSale> Function()? _flashSalesProvider;

  @override
  void emit(CartState state) {
    var next = state;
    final remoteConfig = _remoteConfig;
    if (remoteConfig != null) {
      final tiers =
          ServerCheckoutCapabilities.fromConfigValues(remoteConfig.values)
              .tiers;
      if (!_sameTiers(next.tiers, tiers)) {
        next = next.copyWith(tiers: tiers);
      }
    }
    final flashProvider = _flashSalesProvider;
    if (flashProvider != null) {
      final discounts = _flashDiscountsFor(flashProvider());
      if (!_sameFlash(next.flashDiscounts, discounts)) {
        next = next.copyWith(flashDiscounts: discounts);
      }
    }
    super.emit(next);
  }

  static Map<String, int> _flashDiscountsFor(List<FlashSale> sales) {
    final result = <String, int>{};
    for (final sale in sales) {
      if (result.containsKey(sale.productId)) continue;
      final pct = selectFlashDiscountPct(sales, sale.productId);
      if (pct > 0) result[sale.productId] = pct;
    }
    return result;
  }

  static bool _sameFlash(Map<String, int> a, Map<String, int> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static bool _sameTiers(List<WholesaleTier> a, List<WholesaleTier> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Funnel analytics; null in tests / pre-DI harnesses. Emission is
  /// fire-and-forget and the service buffers/swallows failures, so a
  /// logging outage can never block a cart write.
  final AnalyticsService? _analytics;

  /// B2B (078): wholesale price-list reader. Null in tests / pre-DI
  /// harnesses — cart estimates then always price at catalog values.
  final WholesalePriceSource? wholesalePrices;

  /// Whether the signed-in viewer is a wholesale member (mirrored from
  /// AuthCubit — see [setWholesaleViewer]). Cubit-private: unlike
  /// [CartState.isPremiumMember] it drives no estimate math itself, it
  /// only gates the negotiated price attach/strip.
  bool _isWholesaleViewer = false;

  /// Mirror the signed-in customer's membership tier into the estimate
  /// math (see [CartState.isPremiumMember]). Fired from AuthCubit state
  /// changes in app.dart; no-op when the tier is unchanged.
  void setPremiumMember({required bool isPremium}) {
    if (state.isPremiumMember == isPremium) return;
    emit(state.copyWith(isPremiumMember: isPremium));
  }

  /// Mirror the wholesale tier (078) and keep the cart lines priced in
  /// parity with the server: attaching the negotiated list price makes
  /// every metered `line_total` the client submits match the RPC's
  /// cross-check; stripping on non-wholesale sessions prevents a
  /// wholesale member's in-session prices from surviving a sign-out on
  /// a shared device.
  void setWholesaleViewer({required bool isWholesale}) {
    if (_isWholesaleViewer == isWholesale) return;
    _isWholesaleViewer = isWholesale;
    if (isWholesale) {
      unawaited(_attachWholesalePrices());
    } else {
      _stripWholesalePrices();
    }
  }

  /// Resolves a product id to a [Product] when restoring the cart.
  /// Injected from outside (e.g. the catalog) so this presentation cubit
  /// never imports a data file directly. May be null when the catalog
  /// isn't available yet (e.g. tests); restore then loads items as-is.
  final ProductLookup? _productLookup;

  /// Optional one-shot resolver for every persisted cart id. Supplied by the
  /// composition root so lines outside the cached catalog page do not each
  /// trigger their own request.
  final ProductBatchLookup? productBatchLookup;

  /// Reload persisted items.
  ///
  /// By default this is a startup fill: if the user already acted
  /// (non-empty cart) a late-completing read must NOT clobber live
  /// state (live-found 2026-09-03: stale persisted items replaced
  /// fresh selections mid-checkout and the server was sent the
  /// wrong product). Pass [force] for an explicit manual refresh
  /// (e.g. the error-state retry button).
  Future<void> restore({bool force = false}) async {
    final hadItems = state.items.isNotEmpty;
    emit(state.copyWith(status: CartStatus.loading));
    final lookup = _productLookup ?? (_) => null;
    // Type-test the capability: an extension would bind statically and
    // never reach the concrete batch implementation.
    final batch = _repository is CartBatchHydration
        ? _repository as CartBatchHydration
        : null;
    final result = batch != null
        ? await batch.readCartBatched(
            lookup,
            productsForIds: productBatchLookup,
          )
        : await _repository.readCart(lookup);
    switch (result) {
      case Success(:final value):
        if (force || !hadItems) {
          emit(
            CartState(
              value,
              status: CartStatus.ready,
              isPremiumMember: state.isPremiumMember,
            ),
          );
          // 078: restored products resolve through [productLookup] (live
          // catalog / cache) and never carry a wholesale price — re-attach
          // so persisted metered lines keep passing the server's
          // line-total cross-check after a restart.
          if (_isWholesaleViewer) unawaited(_attachWholesalePrices());
        } else {
          // Keep the user's live items; just leave loading state.
          emit(state.copyWith(status: CartStatus.ready));
        }
      case Failure(:final error):
        // No raw-message payload: the page renders the localized
        // FeedbackView(error) from the status alone (audit 2026-09-21);
        // the cause rides in the log for diagnosis.
        Log.w('Cart restore failed', category: LogCategory.cubit, error: error);
        emit(state.copyWith(status: CartStatus.error));
    }
  }

  /// Re-attempts the failed persistence write for the LIVE items.
  ///
  /// The error-state retry used to re-read the persisted cart, which left
  /// the user's current items unpersisted while showing a ready cart. This
  /// retries exactly what is on screen and only reports ready on success.
  Future<void> retryPersist() async {
    if (state.items.isEmpty) {
      await restore();
      return;
    }
    emit(state.copyWith(status: CartStatus.loading));
    final result = await _repository.writeCart(state.items);
    if (isClosed) return;
    switch (result) {
      case Success():
        emit(state.copyWith(status: CartStatus.ready));
      case Failure(:final error):
        Log.w(
          'Cart persist retry failed',
          category: LogCategory.cubit,
          error: error,
        );
        emit(state.copyWith(status: CartStatus.error));
    }
  }

  /// Re-price cart lines with the viewer's negotiated list prices (078).
  /// Reads [state.items] AFTER the fetch so an add/remove during the
  /// round-trip is included, not clobbered; emits only when something
  /// actually changed. The source fails soft (empty map) — absence of a
  /// price means the line keeps resolving as usual.
  Future<void> _attachWholesalePrices() async {
    final source = wholesalePrices;
    if (source == null || !_isWholesaleViewer) return;
    final ids = state.items.map((item) => item.product.id).toSet();
    if (ids.isEmpty) return;
    final prices = await source.fetchWholesalePrices(ids);
    // Tier re-check AFTER the fetch (M1): a sign-out / downgrade during
    // the round-trip must not re-attach prices onto the stripped cart.
    if (isClosed || !_isWholesaleViewer || prices.isEmpty) return;
    var changed = false;
    final items = state.items.map((item) {
      final price = prices[item.product.id];
      if (price == null || item.product.wholesalePrice == price) return item;
      changed = true;
      return CartItem(
        product: item.product.withWholesalePrice(price),
        color: item.color,
        length: item.length,
        quantity: item.quantity,
        sample: item.sample,
      );
    }).toList();
    if (isClosed || !changed) return;
    emit(state.copyWith(items: items));
  }

  /// Clear injected wholesale prices (sign-out / non-wholesale session on
  /// a shared device): lines fall back to catalog-price estimates. Sync —
  /// the strip must land before any checkout the ex-viewer can start.
  void _stripWholesalePrices() {
    final items = state.items;
    if (!items.any((item) => item.product.wholesalePrice != null)) return;
    emit(
      state.copyWith(
        items: items
            .map(
              (item) => item.product.wholesalePrice == null
                  ? item
                  : CartItem(
                      product: item.product.withWholesalePrice(null),
                      color: item.color,
                      length: item.length,
                      quantity: item.quantity,
                      sample: item.sample,
                    ),
            )
            .toList(),
      ),
    );
  }

  /// The first variant with stock, in the product's declared color/size order.
  /// Falls back to the first declared pair when the whole product is sold out,
  /// so the line still exists and checkout can reject it explicitly.
  ({String color, String length}) _firstAvailableVariant(Product product) {
    if (product.sellByLength) {
      // Metered lines carry the cut in meters ('1.5'), not the catalog size
      // label ('1m'): cutMeters parses the length, so a label would drop the
      // meters and the checkout RPC would reject the line.
      final rawMin = product.minCutMeters ?? 0.5;
      final minCut = rawMin < 0.5 ? 0.5 : rawMin;
      final cut = ((minCut * 2).ceil() / 2).toStringAsFixed(1);
      for (final color in product.colors) {
        if (product.availableCuts(color, cut) > 0) {
          return (color: color, length: cut);
        }
      }
      final color = product.colors.isEmpty ? 'Emerald' : product.colors.first;
      return (color: color, length: cut);
    }
    for (final color in product.colors) {
      for (final length in product.sizes) {
        if (product.availableCuts(color, length) > 0) {
          return (color: color, length: length);
        }
      }
    }
    final color = product.colors.isEmpty ? 'Emerald' : product.colors.first;
    final length = product.sizes.isEmpty ? '2m' : product.sizes.first;
    return (color: color, length: length);
  }

  /// Clamp [quantity] to the cart contract (1..99) and, when the
  /// catalog snapshot carries stock for the variant, to the units
  /// actually available (P2-46) — a quick-add must not build a line
  /// above stock that only fails late at checkout. Variants with no
  /// stock record (legacy/test catalogs) keep the plain 1..99 clamp;
  /// sample lines stay fixed at 1 by the server contract.
  static int _clampQuantityFor(
      Product product, String color, String length, int quantity) {
    final available = product.availableCuts(color, length);
    final cap = available > 0 && available < 99 ? available : 99;
    return quantity.clamp(1, cap).toInt();
  }

  void add(Product product, {String? color, String? length, int quantity = 1}) {
    // Ignore non-positive adds; clamp to the 1..99 update contract
    // and to known variant stock.
    if (quantity <= 0) return;
    // No hard-coded Emerald/2m default: a quick-add from a grid or wishlist has
    // no picker, and a made-up variant the RPC cannot resolve aborts checkout.
    final first = (color == null || length == null)
        ? _firstAvailableVariant(product)
        : null;
    final itemColor = color ?? first!.color;
    final itemLength = length ?? first!.length;
    final item = CartItem(
      product: product,
      color: itemColor,
      length: itemLength,
      quantity: _clampQuantityFor(product, itemColor, itemLength, quantity),
    );
    final old =
        state.items.where((existing) => existing.key == item.key).firstOrNull;
    if (old == null) {
      _emitAndPersist(
        CartState([...state.items, item], status: CartStatus.ready),
      );
    } else {
      update(item.key, old.quantity + item.quantity);
    }
    _logAdd(product, item.quantity);
    // 078 (M2): a wholesale viewer's new line must not stay catalog-priced
    // when the details-page attach missed it (fail-soft error, offline
    // transition) — the fetch re-reads state after the round-trip, so
    // this heals the line without clobbering concurrent edits.
    if (_isWholesaleViewer) unawaited(_attachWholesalePrices());
  }

  /// Add a swatch/sample line for [product]. One sample per color:
  /// re-tapping the button is an idempotent no-op, since sample
  /// quantity is fixed to 1 by the server contract (migration 077).
  /// The line carries `sample: true` into the checkout payload; its
  /// client-side estimate is zero and the server prices it at the
  /// fixed sample price.
  void addSample(Product product, {String color = 'Emerald'}) {
    final item = CartItem(
      product: product,
      color: color,
      length: 'sample',
      quantity: 1,
      sample: true,
    );
    if (state.items.any((existing) => existing.key == item.key)) return;
    _emitAndPersist(
      CartState([...state.items, item], status: CartStatus.ready),
    );
    _logAdd(product, 1, sample: true);
    if (_isWholesaleViewer) unawaited(_attachWholesalePrices());
  }

  /// Funnel event for a successful add. Properties mirror the existing
  /// snake_case event contract: ids are strings, money is minor units, and
  /// `sample` marks the fixed-price swatch line.
  void _logAdd(Product product, int quantity, {bool sample = false}) {
    _analytics?.log(AnalyticsService.addToCart, {
      'product_id': product.id,
      'quantity': quantity,
      'price_cents': product.price.minorUnits,
      if (sample) 'sample': true,
    });
  }

  void update(String key, int quantity) => _emitAndPersist(
        CartState(
          state.items
              .map(
                (item) => item.key == key
                    ? item.copyWith(
                        quantity: item.sample
                            ? 1
                            : _clampQuantityFor(item.product, item.color,
                                item.length, quantity),
                      )
                    : item,
              )
              .toList(),
          status: CartStatus.ready,
        ),
      );

  void remove(String key) => _emitAndPersist(
        CartState(
          state.items.where((item) => item.key != key).toList(),
          status: CartStatus.ready,
        ),
      );

  void clear() =>
      _emitAndPersist(const CartState([], status: CartStatus.ready));

  /// Emit the optimistic [next] state, then await persistence and surface
  /// any failure as a follow-up error state. Persistence errors do NOT
  /// roll back the in-memory state (the user's intent is preserved for the
  /// current session) but are reported so the UI can warn that the cart
  /// won't survive a restart. The error emit uses the *current* state
  /// (not the stale [next]) so a second add during the write isn't clobbered.
  Future<void> _emitAndPersist(CartState next) async {
    emit(next);
    final result = await _repository.writeCart(next.items);
    switch (result) {
      case Success():
        // No-op: optimistic state already emitted.
        break;
      case Failure(:final error):
        if (isClosed) return;
        // Persist failure keeps the items on screen; the full-screen
        // error view with restore retry is the pre-existing signal. No
        // raw-message payload: diagnosis rides in the log, not in state
        // that no widget reads (audit 2026-09-21).
        Log.w('Cart persist failed', category: LogCategory.cubit, error: error);
        emit(state.copyWith(status: CartStatus.error));
    }
  }
}
