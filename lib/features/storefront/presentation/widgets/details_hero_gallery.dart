import 'package:flutter/material.dart';

import '../../../../core/entities/product.dart';
import '../../../../shared/components/app_image.dart';
import '../../../../shared/components/stitch/stitch_hero_carousel.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/catalog_category_label.dart';
import '../../../../shared/theme/app_colors.dart';
import '../../../../shared/theme/app_theme.dart';

/// Screen 10 hero: the shared Stitch carousel plus the frame's
/// "Authentic Como Loom" badge, the 1/N counter and the thumbnail strip.
///
/// The shared carousel is shared with the home page, so this chrome is
/// layered at the details call site instead of changing the shared file.
/// The strip sits over the carousel's bottom-edge dots, replacing them.
class DetailsHeroGallery extends StatefulWidget {
  const DetailsHeroGallery({super.key, required this.product});
  final Product product;

  @override
  State<DetailsHeroGallery> createState() => _DetailsHeroGalleryState();
}

class _DetailsHeroGalleryState extends State<DetailsHeroGallery> {
  int _index = 0;

  List<String> get _images => <String>[
        if (widget.product.imageAsset != null) widget.product.imageAsset!,
        ...widget.product.images,
        if (widget.product.imageAsset == null && widget.product.images.isEmpty)
          '',
      ];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final images = _images;
    final total = images.length;
    final swatch = Color(widget.product.imageColor);
    final labelStyle = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: AppColors.white, fontWeight: FontWeight.w600);

    return ClipRRect(
      borderRadius: AppTheme.cardRadius,
      child: Stack(
        children: [
          StitchHeroCarousel(
            height: 220,
            onPageChanged: (i) => setState(() => _index = i),
            slides: [
              for (final asset in images)
                StitchHeroSlide(
                  imageAsset: asset.isEmpty ? null : asset,
                  imageSemanticsLabel: widget.product.imageAltFor(asset),
                  swatchColor: swatch,
                  eyebrow: catalogCategoryLabel(l, widget.product.category),
                  title: '',
                  subtitle: '',
                ),
            ],
          ),
          PositionedDirectional(
            top: 12,
            start: 12,
            child: Container(
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.scrim,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.authenticComoLoom, style: labelStyle),
                  Text(
                    l.gradeAAA,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.white.withValues(alpha: .85),
                        ),
                  ),
                ],
              ),
            ),
          ),
          // Bottom strip: counter + thumbnails. It is opaque and covers the
          // carousel's dots, so the dots are not kept alongside the strip.
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: Container(
              color: AppColors.scrim,
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Text(
                    '${_index + 1}/$total',
                    key: const Key('details_hero_counter'),
                    style: labelStyle,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Row(
                      key: const Key('details_hero_thumbnails'),
                      children: [
                        for (var i = 0; i < images.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Container(
                            key: ValueKey('details_hero_thumb_$i'),
                            width: 34,
                            height: 34,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: i == _index
                                    ? AppColors.white
                                    : AppColors.white.withValues(alpha: .35),
                                width: i == _index ? 2 : 1,
                              ),
                            ),
                            child: images[i].isEmpty
                                ? ColoredBox(color: swatch)
                                : AppImage(
                                    source: images[i],
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
