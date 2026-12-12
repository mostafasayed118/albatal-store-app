import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import '../../../../core/entities/product.dart';
import '../../../../core/entities/profile.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/components/stitch/wishlist_heart.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/analytics_service.dart';
import '../../../../shared/services/connectivity_gate.dart';
import '../../../../shared/services/image_compressor.dart';
import '../../../../shared/services/product_share_service.dart';
import '../../../../shared/services/share_service.dart';
import '../../../../shared/services/whatsapp_share_service.dart';
// P2-30: deep import — the auth barrel is domain-only (no AuthCubit).
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/pricing/cut_length_pricing.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../../domain/repositories/recently_viewed_store.dart';
import '../../domain/repositories/reviews_repository.dart';
import '../../domain/repositories/wholesale_price_source.dart';
import '../cubit/product_details_cubit.dart';
import '../cubit/wishlist_cubit.dart';
import '../widgets/add_to_cart_button.dart';
import '../widgets/authenticity_note.dart';
import '../widgets/back_in_stock_toggle.dart';
import '../widgets/delivery_info.dart';
import '../widgets/details_hero_gallery.dart';
import '../widgets/name_and_price.dart';
import '../widgets/offline_catalog_view.dart';
import '../widgets/product_details_section.dart';
import '../widgets/rating_stars.dart';
import '../widgets/related_card.dart';
import '../widgets/reviews_section.dart';
import '../widgets/size_guide_sheet.dart';
import '../widgets/variant_selector.dart';
import '../widgets/wishlist_toggle_icon.dart';

/// Product details. All dependencies are constructor-injected (audit
/// P1): the router resolves them at the composition root, widget tests
/// pass fakes directly. The optional [gate] (Task #8) lets the cubit
/// tag offline loads so a network-miss while offline shows the
/// friendly notice instead of a hard error.
class DetailsPage extends StatefulWidget {
  const DetailsPage({
    super.key,
    required this.id,
    required CatalogRepository catalogRepository,
    required this.whatsappShareService,
    required this.shareService,
    this.reviewsRepository,
    this.recentlyViewed,
    this.imageCompressor,
    this.wholesalePrices,
    this.analytics,
    this.onViewed,
    this.capabilities,
    ConnectivityGate? gate,
  })  : _catalogRepository = catalogRepository,
        _gate = gate;

  final String id;
  final CatalogRepository _catalogRepository;
  final ConnectivityGate? _gate;

  /// B2B (078): the viewer's tier for the price-list fetch, read at load
  /// time (the tier is admin-managed — it never changes mid-page). Null
  /// when no AuthCubit sits above this tree (pre-DI widget tests): the
  /// page then behaves exactly like a guest — no list-price query.
  static MembershipTier? _viewerTierOf(BuildContext context) {
    try {
      return context.read<AuthCubit>().state.profile?.tier;
    } catch (_) {
      return null;
    }
  }

  /// B2B (078): wholesale price-list reader. Null in widget tests that
  /// pump the page pre-DI (fail-soft) — the page then always renders
  /// catalog prices.
  final WholesalePriceSource? wholesalePrices;

  /// Funnel analytics, resolved at the composition root. Null in pre-DI
  /// widget tests; the cubit then simply skips the emission.
  final AnalyticsService? analytics;

  /// App-scoped recently-viewed recorder (P2-3). The route builder passes
  /// the live cubit so the home strip updates in-session; null in tests.
  final void Function(Product product)? onViewed;

  /// #13: WhatsApp-first share service (wa.me universal link), resolved
  /// at the composition root — the page never service-locates.
  final WhatsAppShareService whatsappShareService;

  /// §5: generic platform share sheet, the fallback next to the
  /// WhatsApp-first option. Required, resolved at the composition root —
  /// the view never service-locates (audit DIP: no getIt in views);
  /// widget tests pass a no-op fake.
  final ShareService shareService;

  /// §9: approved customer reviews. Null (pre-DI widget tests, or the
  /// 050 migration not yet registered) hides the reviews section —
  /// the page never breaks.
  final ReviewsRepository? reviewsRepository;

  /// §4 review-photo compression, resolved at the composition root.
  /// Null (pre-DI widget tests) falls back to the uncompressed bytes.
  final ImageCompressor? imageCompressor;

  /// #3: app-scoped recently-viewed store. Null in widget tests that
  /// pump the page pre-DI (fail-soft).
  final RecentlyViewedStore? recentlyViewed;

  /// Server-driven checkout capabilities (P1-18), resolved at the
  /// composition root from `app_config`. Null (pre-DI widget tests)
  /// falls back to [ServerCheckoutCapabilities.fallback] at the
  /// widget layer.
  final ServerCheckoutCapabilities? capabilities;

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage> {
  late final ProductDetailsCubit _cubit;

  @override
  void initState() {
    super.initState();
    // #3: record the view into the app-scoped store injected at the
    // composition root; null in widget tests that pump pre-DI.
    //
    // B2B (078): the tier is read once per load — it is admin-managed
    // and never changes mid-page, so no subscription is needed.
    _cubit = ProductDetailsCubit(
      widget._catalogRepository,
      gate: widget._gate,
      recentlyViewed: widget.recentlyViewed,
      wholesalePrices: widget.wholesalePrices,
      analytics: widget.analytics,
      onViewed: widget.onViewed,
    )..loadProduct(
        widget.id,
        viewerTier: DetailsPage._viewerTierOf(context),
      );
  }

  @override
  void dispose() {
    unawaited(_cubit.close());
    super.dispose();
  }

  /// #13: WhatsApp-first share — localized prefill (name + price + deep
  /// link) handed to the wa.me universal link. A launch that no external
  /// app takes must still acknowledge the tap: the shared floating-error
  /// helper (never a raw snackbar), mirroring the Support page pattern.
  Future<void> _shareOnWhatsApp(BuildContext context, Product p) async {
    final launched = await widget.whatsappShareService.share(context.l10n
        .whatsappShareProductMessage(
            p.name, moneyText(context.l10n, p.price), productUrl(p.id)));
    if (!launched && context.mounted) {
      showFloatingError(context, context.l10n.couldNotOpenLink);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    return BlocProvider.value(
      value: _cubit,
      // Outer builder covers status/product/related only: color/length/
      // quantity ticks rebuild the selector + CTA below, never the
      // gallery or the related strip.
      child: BlocBuilder<ProductDetailsCubit, DetailsState>(
        buildWhen: (previous, current) =>
            previous.status != current.status ||
            previous.product != current.product ||
            previous.relatedProducts != current.relatedProducts,
        builder: (context, s) {
          final p = s.product;
          if (s.status == DetailsStatus.loading ||
              s.status == DetailsStatus.initial) {
            return const Scaffold(
              body: FeedbackView(type: FeedbackViewType.loading),
            );
          }
          if (s.status == DetailsStatus.notFound) {
            return Scaffold(
              appBar: AppBar(),
              body: FeedbackView(
                type: FeedbackViewType.empty,
                // Deep links can point at retired products; say so and
                // offer the way back (was a bare "no results" text).
                icon: Icons.search_off,
                title: l.noResultsFound,
                body: l.emptyBody,
                actionLabel: l.returnHome,
                onAction: () => context.go(Routes.home),
              ),
            );
          }
          if (s.status == DetailsStatus.error) {
            return Scaffold(
              appBar: AppBar(),
              // Task #8: a failed probe while offline is a cache miss,
              // not a product error — offer the offline notice + retry.
              body: s.isOffline
                  ? OfflineCatalogView(
                      onRetry: () => context
                          .read<ProductDetailsCubit>()
                          .loadProduct(widget.id,
                              viewerTier: DetailsPage._viewerTierOf(context)))
                  : FeedbackView(
                      type: FeedbackViewType.error,
                      onAction: () => context
                          .read<ProductDetailsCubit>()
                          .loadProduct(widget.id,
                              viewerTier: DetailsPage._viewerTierOf(context)),
                    ),
            );
          }
          if (p == null) {
            return const Scaffold(
              body: FeedbackView(type: FeedbackViewType.error),
            );
          }
          return Scaffold(
            appBar: AppBar(
              // Product name beats a category label for in-page context
              // (UX-047); long names ellipsize instead of wrapping.
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                WishlistToggleIcon(productId: p.id),
                // #13: WhatsApp-first — the direct option leads, generic
                // share sheet stays as the fallback.
                IconButton(
                  tooltip: l.whatsappShareProduct,
                  onPressed: () => unawaited(_shareOnWhatsApp(context, p)),
                  icon: const Icon(Icons.chat_outlined),
                ),
                IconButton(
                  tooltip: l.shareProduct,
                  onPressed: () => unawaited(widget.shareService.shareText(
                      l.shareProductMessage(p.name, productUrl(p.id)))),
                  icon: const Icon(Icons.share_outlined),
                ),
              ],
            ),
            body: ResponsiveShell(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Stitch gallery card (spec §4): media clipped to the 16dp
                  // card radius so page-view edges never escape the card.
                  // DetailsHeroGallery keeps the shared carousel untouched
                  // and layers the frame's badge, counter and thumbnails.
                  final gallery = Stack(
                    children: [
                      DetailsHeroGallery(product: p),
                      PositionedDirectional(
                        top: 12,
                        end: 12,
                        child: BlocBuilder<WishlistCubit, WishlistState>(
                          builder: (context, wishlist) {
                            final wishlisted = wishlist.ids.contains(p.id);
                            return Semantics(
                              button: true,
                              selected: wishlisted,
                              label:
                                  '${wishlisted ? l.removeFromWishlistAction : l.addToWishlist}, ${p.name}',
                              child: GestureDetector(
                                onTap: () =>
                                    context.read<WishlistCubit>().toggle(p.id),
                                child: Container(
                                  // 20px glyph + 14px padding each side keeps
                                  // the touch target at the 48dp house floor.
                                  padding: const EdgeInsetsDirectional.all(14),
                                  decoration: BoxDecoration(
                                    color:
                                        scheme.surface.withValues(alpha: .85),
                                    shape: BoxShape.circle,
                                  ),
                                  child: WishlistHeart(
                                    isWishlisted: wishlisted,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                  final info = <Widget>[
                    // Wave 1 (AUD-001): the headline price follows the
                    // selected variant so an override is visible before
                    // the shopper adds to cart.
                    BlocBuilder<ProductDetailsCubit, DetailsState>(
                      buildWhen: (previous, current) =>
                          previous.product != current.product ||
                          previous.color != current.color ||
                          previous.length != current.length,
                      builder: (context, ns) => NameAndPrice(
                        product: p,
                        selectedColor: ns.color,
                        selectedLength: ns.length,
                      ),
                    ),
                    if (p.reviewCount > 0) ...[
                      const SizedBox(height: 8),
                      RatingStars(product: p),
                    ],
                    // §9: approved customer reviews + submit affordance.
                    const SizedBox(height: 8),
                    ReviewsSection(
                      productId: p.id,
                      repository: widget.reviewsRepository,
                      imageCompressor: widget.imageCompressor,
                    ),
                    const SizedBox(height: 20),
                    // Selection-only rebuild: variant/quantity ticks must not
                    // replay the gallery or related builders above.
                    BlocBuilder<ProductDetailsCubit, DetailsState>(
                      buildWhen: (previous, current) =>
                          previous.product != current.product ||
                          previous.color != current.color ||
                          previous.length != current.length ||
                          previous.quantity != current.quantity,
                      builder: (context, vs) => VariantSelector(
                        product: p,
                        state: vs,
                        capabilities: widget.capabilities ??
                            ServerCheckoutCapabilities.fallback,
                      ),
                    ),
                    // Task #5: when the selected variant is out of stock,
                    // offer the back-in-stock alert toggle.
                    BlocBuilder<ProductDetailsCubit, DetailsState>(
                      buildWhen: (previous, current) =>
                          previous.product != current.product ||
                          previous.stock != current.stock,
                      builder: (context, vs) => vs.product != null &&
                              vs.stock <= 0
                          ? Padding(
                              padding: const EdgeInsetsDirectional.only(top: 8),
                              child: BackInStockToggle(product: p),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(height: 20),
                    DeliveryInfo(l: l, scheme: scheme),
                    // Item 1: the Light frame shows the authenticity note;
                    // the Dark frame omits it.
                    if (Theme.of(context).brightness == Brightness.light) ...[
                      const SizedBox(height: 8),
                      AuthenticityNote(l: l, scheme: scheme),
                    ],
                    if (p.description != null) ...[
                      const SizedBox(height: 20),
                      Text(l.description,
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(p.description!),
                    ],
                    ProductDetailsSection(product: p, l: l),
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      onPressed: () => showSizeGuide(context),
                      icon: const Icon(Icons.straighten, size: 18),
                      label: Text(l.sizeGuide),
                    ),
                    const SizedBox(height: 12),
                    if (s.relatedProducts.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(l.relatedProducts,
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: RelatedCard.heightFor(context),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: s.relatedProducts.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, i) => RelatedCard(
                            product: s.relatedProducts[i],
                            onTap: () => context
                                .push(Routes.product(s.relatedProducts[i].id)),
                          ),
                        ),
                      ),
                    ],
                  ];

                  if (constraints.maxWidth < 900) {
                    return ListView(
                      padding: const EdgeInsetsDirectional.all(16),
                      children: [
                        gallery,
                        const SizedBox(height: 20),
                        ...info,
                        const SizedBox(height: 80),
                      ],
                    );
                  }
                  // Tablet/desktop: media column stays put while the info
                  // column scrolls; a single 1200px-wide column wasted the
                  // extra width and pushed the CTA far below the fold.
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: ListView(
                          padding: const EdgeInsetsDirectional.all(16),
                          children: [gallery],
                        ),
                      ),
                      Expanded(
                        flex: 6,
                        child: ListView(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                              0, 16, 16, 16),
                          children: [...info, const SizedBox(height: 80)],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            bottomNavigationBar: BlocBuilder<ProductDetailsCubit, DetailsState>(
              buildWhen: (previous, current) =>
                  previous.product != current.product ||
                  previous.color != current.color ||
                  previous.length != current.length ||
                  previous.quantity != current.quantity,
              builder: (context, cs) => AddToCartButton(
                state: cs,
                l: l,
                scheme: scheme,
                capabilities:
                    widget.capabilities ?? ServerCheckoutCapabilities.fallback,
              ),
            ),
          );
        },
      ),
    );
  }
}
