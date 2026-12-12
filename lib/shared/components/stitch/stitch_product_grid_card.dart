import 'package:flutter/material.dart';

import '../../../core/entities/product.dart';
import '../../components/feedback.dart';
import '../../extensions/build_context_x.dart';
import '../../l10n/catalog_category_label.dart';
import '../../l10n/money_copy.dart';
import '../../theme/app_colors.dart';
import '../../theme/contrast.dart';
import '../app_card.dart';
import '../app_image.dart';
import 'wishlist_heart.dart';

/// Stitch 2-col product grid card — surface, outlineVariant border, square media.
///
/// Tokens: Card radius 16, border outlineVariant 1dp, inner media
/// square 1:1, favorite 20dp heart top-end, EdgeInsetsDirectional,
/// InkSparkle via Card InkWell, heart uses InkWell circle.
class StitchProductGridCard extends StatelessWidget {
  const StitchProductGridCard({
    super.key,
    required this.product,
    this.onTap,
    this.onWishlist,
    this.isWishlisted = false,
    this.onAddToCart,
  });

  final Product product;
  final VoidCallback? onTap;
  final VoidCallback? onWishlist;
  final bool isWishlisted;

  /// Stitch card-level Add to Cart (design screen 12). Null hides the
  /// button on surfaces that do not own a cart.
  final VoidCallback? onAddToCart;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l = context.l10n;
    // §17: screen readers hear one coherent card — name, price and
    // availability — instead of a scatter of unrelated texts.
    return Semantics(
      container: true,
      button: true,
      label: '${product.name}, ${moneyText(l, product.cardPrice)}',
      child: RepaintBoundary(
        child: AppCard(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Media flexes to absorb the cell height left over after
                // the text block. The text block's intrinsic height scales
                // with the user's font size, so a fixed square overflowed
                // by 7.6px on a 360dp device (device-found 2026-09-13);
                // BoxFit.cover degrades the crop instead of the layout.
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: Color(product.imageColor),
                        child: AppImage(
                          source: product.imageAsset,
                          fit: BoxFit.cover,
                          cacheWidth: 420,
                          cacheHeight: 420,
                          placeholder: Icon(
                            Icons.texture,
                            color: onSwatchColor(Color(product.imageColor)),
                            size: 32,
                          ),
                        ),
                      ),
                      // Remnant badge top-start (Batch 3 #3): only for
                      // in-stock flagged variants — sold-out remnants
                      // don't badge (Product.hasRemnant). The text block
                      // below keeps its layout; the badge floats on media.
                      if (product.hasRemnant)
                        PositionedDirectional(
                          top: 8,
                          start: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              l.remnant,
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onTertiaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      // Wishlist heart top-end — 48px touch target with an
                      // accessible name (action + product, selected state).
                      PositionedDirectional(
                        top: 8,
                        end: 8,
                        child: Semantics(
                          button: true,
                          selected: isWishlisted,
                          label:
                              '${isWishlisted ? l.removeFromWishlistAction : l.addToWishlist}, ${product.name}',
                          child: Material(
                            color: scheme.surface.withValues(alpha: 0.92),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: onWishlist == null
                                  ? null
                                  : () {
                                      hapticTap();
                                      onWishlist!();
                                    },
                              customBorder: const CircleBorder(),
                              child: SizedBox(
                                width: 48,
                                height: 48,
                                child: Center(
                                  child: WishlistHeart(
                                    isWishlisted: isWishlisted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Quick-add bottom-end overlay on the media (P2-06):
                      // it used to sit in the price row, where its 48px
                      // squeezed the price text to a clip at 1.4x scale
                      // (caught by home_text_scale_test). Overlaying the
                      // image leaves the price row at full width.
                      if (onAddToCart != null)
                        PositionedDirectional(
                          bottom: 8,
                          end: 8,
                          child: Semantics(
                            button: true,
                            label: '${l.addToCart}, ${product.name}',
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: FilledButton(
                                key: ValueKey('catalogQuickAdd_${product.id}'),
                                onPressed: () {
                                  hapticTap();
                                  onAddToCart!();
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.secondaryContainer,
                                  foregroundColor: AppColors.onPrimary,
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(48, 48),
                                  shape: const CircleBorder(),
                                ),
                                child: const Icon(
                                  Icons.add_shopping_cart,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        catalogCategoryLabel(l, product.category),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  moneyText(l, product.cardPrice),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelLarge?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (product.oldPrice != null)
                                  Text(
                                    moneyText(l, product.oldPrice!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
