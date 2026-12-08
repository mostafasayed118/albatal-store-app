import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/product.dart';
import '../../../../core/entities/profile.dart';
import '../../../../shared/services/analytics_service.dart';
import '../../../../shared/services/connectivity_gate.dart';
import '../../../../shared/services/logger.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../../domain/repositories/recently_viewed_store.dart';
import '../../domain/repositories/wholesale_price_source.dart';

enum DetailsStatus { initial, loading, ready, notFound, error }

final class DetailsState extends Equatable {
  const DetailsState({
    this.status = DetailsStatus.initial,
    this.product,
    this.relatedProducts = const [],
    this.color = '',
    this.length = '',
    this.quantity = 1,
    this.isOffline = false,
  });

  final DetailsStatus status;
  final Product? product;
  final List<Product> relatedProducts;
  final String color;
  final String length;
  final int quantity;

  /// Connectivity truth sampled at load time (Task #8 offline catalog).
  /// An error / not-found while offline renders a friendly offline
  /// notice instead of the generic error FeedbackView; a ready state
  /// under `isOffline` was resolved from the persistent catalog cache.
  final bool isOffline;

  /// Stock for the currently selected variant, in whole cuts.
  ///
  /// A metered cut resolves through the `1m` baseline variant (migration
  /// 077); fixed-size products keep the direct `color-length` lookup.
  int get stock => product?.availableCuts(color, length) ?? 0;
  bool get inStock => stock > 0;

  DetailsState copyWith({
    DetailsStatus? status,
    Product? product,
    List<Product>? relatedProducts,
    String? color,
    String? length,
    int? quantity,
    bool? isOffline,
  }) =>
      DetailsState(
        status: status ?? this.status,
        product: product ?? this.product,
        relatedProducts: relatedProducts ?? this.relatedProducts,
        color: color ?? this.color,
        length: length ?? this.length,
        quantity: quantity ?? this.quantity,
        isOffline: isOffline ?? this.isOffline,
      );

  @override
  List<Object?> get props => [
        status,
        product,
        relatedProducts,
        color,
        length,
        quantity,
        isOffline,
      ];
}

final class ProductDetailsCubit extends Cubit<DetailsState> {
  ProductDetailsCubit(this._catalogRepository,
      {this.recentlyViewed,
      this.wholesalePrices,
      this.onViewed,
      ConnectivityGate? gate,
      AnalyticsService? analytics})
      : _gate = gate,
        _analytics = analytics,
        super(const DetailsState());

  final CatalogRepository _catalogRepository;

  /// #3: app-scoped recently-viewed store. Null in widget tests that
  /// pump the page without the store registered (fail-soft probe).
  final RecentlyViewedStore? recentlyViewed;

  /// App-scoped in-session recorder (P2-3). When provided it owns the
  /// update — the store-only path never refreshed the home strip, because
  /// the strip listens to [RecentlyViewedCubit], not to the store.
  final void Function(Product product)? onViewed;

  /// B2B (078): wholesale price-list reader. Null in widget tests /
  /// pre-DI harnesses — the page then never surfaces negotiated prices.
  /// Only consulted when [loadProduct] receives a wholesale viewer tier.
  final WholesalePriceSource? wholesalePrices;

  /// Optional connectivity truth (Task #8). Null keeps the legacy
  /// online-assumption behaviour for existing test seams.
  final ConnectivityGate? _gate;

  /// Funnel analytics; null in pre-DI widget tests. The ready emit is the
  /// single per-open hook, so selection changes and rebuilds never
  /// duplicate `product_view`.
  final AnalyticsService? _analytics;

  /// Generation counter against A→B clobber: every [loadProduct] call
  /// bumps it, and each async continuation bails when its generation is
  /// stale — a slow related-fetch for product A can no longer overwrite
  /// product B's ready state after rapid navigation.
  int _generation = 0;

  /// Load a product by id from the catalog repository.
  ///
  /// First attempts a single-row [fetchProductById] query (1 query, not N).
  /// Falls back to the full [fetchProducts] scan if the single fetch fails.
  /// Related products come from the category-scoped [fetchRelated] query —
  /// never the full catalog pull.
  ///
  /// [viewerTier] drives the B2B price-list fetch (078): a wholesale
  /// member's product is re-emitted carrying the negotiated list price so
  /// every downstream estimate (CTA, metered line, cart) matches the
  /// totals the server validates. Everyone else skips the query entirely.
  Future<void> loadProduct(String id, {MembershipTier? viewerTier}) async {
    final generation = ++_generation;
    final offline = _gate?.current == false;
    emit(DetailsState(status: DetailsStatus.loading, isOffline: offline));

    try {
      final singleResult = await _catalogRepository.fetchProductById(id);
      if (isClosed || generation != _generation) return;
      final singleProduct = singleResult.when(
        success: (product) => product,
        failure: (_) => null,
      );
      if (singleProduct != null) {
        var related = <Product>[];
        try {
          final relatedResult = await _catalogRepository.fetchRelated(
            singleProduct.category,
            excludeId: singleProduct.id,
          );
          if (isClosed || generation != _generation) return;
          related = relatedResult.when(
            success: (items) => items,
            failure: (_) => <Product>[],
          );
        } catch (e) {
          if (isClosed || generation != _generation) return;
          Log.w('Product details related fetch failed.', error: e);
          related = <Product>[];
        }
        if (isClosed || generation != _generation) return;
        emit(_readyState(singleProduct, related, offline: offline));
        unawaited(_attachWholesalePrice(singleProduct, viewerTier, generation));
        return;
      }

      // Retain the legacy full-catalog fallback, but only accept the requested id.
      final result = await _catalogRepository.fetchProducts();
      if (isClosed || generation != _generation) return;
      await result.when<Future<void>>(
        success: (allProducts) async {
          final matches = allProducts.where((x) => x.id == id);
          Product? product = matches.isEmpty ? null : matches.first;
          if (product == null) {
            // The legacy snapshot may predate pagination and hold only the
            // first page. Resolve the deep-linked id directly before giving
            // up: one bounded batch of one, never a full catalog re-fetch.
            // Type-test the capability interface: calling the name on the
            // plain CatalogRepository type binds the extension statically
            // and would never reach the concrete paginated repository.
            final paging = _catalogRepository is CatalogPagingRepository
                ? _catalogRepository as CatalogPagingRepository
                : null;
            final byId = paging != null
                ? await paging.fetchProductsByIds([id])
                : await _catalogRepository.fetchProductsByIds([id]);
            if (isClosed || generation != _generation) return;
            product = byId.when(
              success: (items) => items.isEmpty ? null : items.first,
              failure: (_) => null,
            );
            if (product == null) {
              emit(DetailsState(
                  status: DetailsStatus.notFound, isOffline: offline));
              return;
            }
            final Product target = product;
            var related = <Product>[];
            try {
              final relatedResult = await _catalogRepository.fetchRelated(
                target.category,
                excludeId: target.id,
              );
              if (isClosed || generation != _generation) return;
              related = relatedResult.when(
                success: (items) => items,
                failure: (_) => <Product>[],
              );
            } catch (e) {
              if (isClosed || generation != _generation) return;
              Log.w('Product details related fetch failed.', error: e);
              related = <Product>[];
            }
            if (isClosed || generation != _generation) return;
            emit(_readyState(target, related, offline: offline));
            unawaited(_attachWholesalePrice(target, viewerTier, generation));
            return;
          }
          final Product target = product;
          final related = allProducts
              .where((x) => x.category == target.category && x.id != target.id)
              .toList();
          emit(_readyState(target, related, offline: offline));
          unawaited(_attachWholesalePrice(target, viewerTier, generation));
        },
        // No raw-message payload: the page renders the localized
        // FeedbackView(error) from the status alone (audit 2026-09-21 -
        // the field was write-only English diagnosis).
        failure: (_) async => emit(DetailsState(
          status: DetailsStatus.error,
          isOffline: offline,
        )),
      );
    } catch (e) {
      if (isClosed || generation != _generation) return;
      Log.w('Product details load failed.', error: e);
      emit(DetailsState(
        status: DetailsStatus.error,
        isOffline: offline,
      ));
    }
  }

  /// B2B (078): fetch the viewer's negotiated price for [product] and
  /// re-emit it carrying [Product.wholesalePrice]. Fire-and-forget after
  /// the ready emit — the page paints catalog prices immediately, then
  /// the wholesale price lands (generation-guarded against A→B races;
  /// a stale continuation can never re-price the wrong product).
  Future<void> _attachWholesalePrice(
    Product product,
    MembershipTier? viewerTier,
    int generation,
  ) async {
    final store = wholesalePrices;
    if (store == null || viewerTier != MembershipTier.wholesale) return;
    try {
      final prices = await store.fetchWholesalePrices([product.id]);
      if (isClosed || generation != _generation) return;
      final price = prices[product.id];
      final current = state.product;
      // Guard both staleness axes: a newer loadProduct replaced the
      // product, or the price-list row simply does not exist (absence
      // means "resolve as usual" — no re-emit, no clobber).
      if (price == null || current == null || current.id != product.id) return;
      emit(state.copyWith(product: current.withWholesalePrice(price)));
    } catch (e) {
      if (isClosed || generation != _generation) return;
      Log.w('Wholesale price attach failed.', error: e);
    }
  }

  DetailsState _readyState(Product product, List<Product> related,
      {bool offline = false}) {
    // #3/P2-3: record the view before the ready emit so the home strip is
    // already fresh when the shopper returns. The callback path updates the
    // app-scoped cubit (which persists through the same store); the direct
    // store path is the pre-DI fallback.
    final viewed = onViewed;
    if (viewed != null) {
      viewed(product);
    } else {
      recentlyViewed?.record(product);
    }
    _analytics?.log(AnalyticsService.productView, {
      'product_id': product.id,
      'name': product.name,
      'category': product.category,
      'price_cents': product.price.minorUnits,
    });
    return DetailsState(
      status: DetailsStatus.ready,
      product: product,
      relatedProducts: related,
      color: product.colors.isNotEmpty ? product.colors.first : '',
      length: product.sizes.isNotEmpty ? product.sizes.first : '',
      isOffline: offline,
    );
  }

  void color(String value) {
    // Reject values outside the loaded product's variant set (stale chips
    // from a previous product must not silently select nothing).
    final colors = state.product?.colors;
    if (colors != null && colors.isNotEmpty && !colors.contains(value)) return;
    emit(state.copyWith(color: value));
  }

  void length(String value) {
    final sizes = state.product?.sizes;
    if (sizes != null && sizes.isNotEmpty && !sizes.contains(value)) return;
    emit(state.copyWith(length: value));
  }

  /// §10: custom cut length for sell-by-length fabrics. Clamps to the
  /// product's minimum cut and snaps to 0.5 m steps; produces the same
  /// `'<m>m'` length-string contract the cart/checkout already use.
  void setCutLength(double meters) {
    final product = state.product;
    if (product == null || !product.sellByLength) return;
    // Corrupt catalog values must never throw: clamp() throws when
    // lower > upper, so bound the minimum cut into the valid grid first.
    final minCut = (product.minCutMeters ?? 0.5).clamp(0.5, 50.0);
    var clamped = meters.clamp(minCut, 50.0);
    // snap to 0.5 m grid (away from zero so 0.4 -> 0.5, not 0.0)
    final snapped = (clamped * 2).roundToDouble() / 2;
    clamped = snapped < minCut ? minCut : snapped;
    emit(state.copyWith(length: clamped.toStringAsFixed(1)));
  }

  void quantity(int value) {
    // Out-of-stock variants pin to 1: the old `stock > 0 ? stock : 99`
    // fallback opened a 1..99 range for a variant that cannot be bought.
    final stock = state.stock;
    if (stock <= 0) {
      if (state.quantity != 1) emit(state.copyWith(quantity: 1));
      return;
    }
    emit(state.copyWith(quantity: value.clamp(1, stock).toInt()));
  }
}
