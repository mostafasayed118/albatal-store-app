import '../../../core/entities/money.dart';
import '../../../core/entities/product.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/services/logger.dart';
import '../../../shared/services/storage_service.dart';
import '../domain/entities/flash_sale.dart';

/// Placeholder tint used when a product row carries no image — the value the
/// network path has always written.
const _placeholderImageColor = 0xFF888888;

/// The single [Product] mapper for the storefront data layer.
///
/// Both the Supabase row path ([ProductCodec.fromRow]) and the local JSON
/// cache path ([ProductCodec.encode] / [ProductCodec.decode]) build
/// [Product] here. They used to be two hand-written constructions that
/// drifted apart: the cache path silently dropped `images`, `sizes`,
/// `colors`, `stock`, `rating` and `reviewCount`, so any product restored
/// from SharedPreferences lost them.
extension ProductCodec on Product {
  /// Shared product select shape (single source of truth). The list and
  /// single-row queries must return identical column shapes — [fromRow]
  /// is written against exactly these keys, so a divergence between the
  /// two queries would silently change the decoded product (e.g. missing
  /// images) depending on which path loaded it.
  static const productSelect = '''
            id, name, slug, description, composition, care, origin,
            width_cm, gsm, sell_by_length, min_cut_meters, color_name,
            base_price, old_price, rating, review_count,
            categories!inner(name),
            product_variants(product_id, size, color, stock, price_override, is_remnant),
            product_images(storage_path, sort_order, alt_text)
          ''';

  /// Builds a [Product] from a joined `products` row with `product_variants`
  /// and `product_images` embedded.
  ///
  /// Total decode (audit P2): every field degrades to the entity default
  /// instead of throwing, so one malformed row can never crash the whole
  /// catalog load. Rows without a usable `id` or `name` return null —
  /// callers skip them (same contract as [FlashSaleCodec.fromRow]).
  ///
  /// Product images resolve to width-bounded render URLs (audit P0-4):
  /// [Product.imageAsset] carries the primary at the grid budget and
  /// [Product.images] the whole list at the detail budget.
  static Product? fromRow(
    Map<String, dynamic> row,
    List<Map<String, dynamic>> variants, {
    required StorageService storageService,
  }) {
    final id = safeString(row, 'id');
    final name = safeString(row, 'name');
    if (id.isEmpty || name.isEmpty) return null;

    final basePrice = safeInt(row, 'base_price');
    // Fail-closed visibility (Batch 1): a corrupt non-positive price is
    // logged with the product id and the row is skipped, so a bad row can
    // never render as a silent "free" product (or trip the Money assert
    // in debug builds).
    if (basePrice <= 0) {
      Log.w(
          'storefront product $id skipped: non-positive base_price $basePrice');
      return null;
    }
    final oldPriceRaw = optInt(row, 'old_price');
    final oldPrice =
        (oldPriceRaw == null || oldPriceRaw <= 0) ? null : oldPriceRaw;

    // Derive sizes and colors from variants. Malformed variant rows are
    // skipped rather than throwing into the repository.
    final sizeSet = <String>{};
    final colorSet = <String>{};
    final stockMap = <String, int>{};
    final remnantKeys = <String>{};
    // AUD-001 (Wave 1): variant overrides ARE the charged price on the
    // server (`COALESCE(list, override, base)`), so they must ride on
    // the entity for every display surface. Only positive overrides
    // are stored — null/non-positive degrades to the catalog price,
    // exactly like the server's COALESCE.
    final variantPriceMap = <String, Money>{};

    for (final v in variants) {
      final size = safeString(v, 'size');
      final color = safeString(v, 'color');
      if (size.isEmpty || color.isEmpty) continue;
      sizeSet.add(size);
      colorSet.add(color);
      final key = '$color-$size';
      stockMap[key] = safeInt(v, 'stock');
      final overrideRaw = v['price_override'];
      if (overrideRaw is num && overrideRaw > 0) {
        variantPriceMap[key] = Money(overrideRaw.toInt());
      }
      // Rows without the key (older caches, hand-built rows) degrade to
      // false. Live queries always carry it — productSelect requests
      // is_remnant, which requires migration 076 applied (see the
      // landing-sequence note on Product.remnants).
      if (safeBool(v, 'is_remnant')) remnantKeys.add(key);
    }

    // Category name via the join.
    final category = safeString(safeMap(row['categories']), 'name');

    // Width-bounded render URLs (audit 2026-09-14 P0-4). Storage serves the
    // downsized variant instead of the full upload, with one budget per
    // surface class because a single image feeds two very different
    // consumers:
    //   • cards + thumbnails  → [Product.imageAsset], the primary image at
    //     `StorageService.gridImageWidth` (420) — grid card, flash-sale row,
    //     hero, related/cart/wishlist thumbnails.
    //   • detail gallery/zoom → [Product.images], every image at
    //     `StorageService.detailImageWidth` (720). Zoom shares this list, so a
    //     product's photos are fetched once and never at original resolution.
    // The bare public URL survives only as the fail-open fallback INSIDE the
    // width helper: a path with no renderable extension still renders.
    // Rendering is cached in the presentation layer — `ProductImageResolver`
    // / `AppImage` wrap `CachedNetworkImage` for every remote product image.
    // Map product_images → imageUrls via StorageService, ordered by sort_order.
    // The uploaded objects carry a one-year cache lifetime
    // (`StorageService.productImageCacheSeconds`), which is safe precisely
    // because a replaced image lands on a fresh UUID path, never over the old
    // one — so a long-lived cache entry can never go stale.
    final rawImages = row['product_images'];
    final imageRows = rawImages is List
        ? rawImages.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    imageRows.sort((a, b) {
      final sortOrderComparison =
          safeInt(a, 'sort_order').compareTo(safeInt(b, 'sort_order'));
      if (sortOrderComparison != 0) {
        return sortOrderComparison;
      }
      return safeString(a, 'storage_path')
          .compareTo(safeString(b, 'storage_path'));
    });
    final imagePaths = imageRows
        .map((m) => m['storage_path'])
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .toList();
    final imageUrls = imagePaths
        .map((p) => storageService.getProductImageUrlForWidth(
              p,
              StorageService.detailImageWidth,
            ))
        .where((u) => u.isNotEmpty)
        .toList();
    // Alt text keyed by the exact render URL the gallery paints (090).
    // Blank captions are omitted, never rendered as empty semantics.
    final imageAlts = <String, String>{};
    for (final m in imageRows) {
      final path = m['storage_path'];
      final alt = optString(m, 'alt_text')?.trim();
      if (path is! String || path.isEmpty || alt == null || alt.isEmpty) {
        continue;
      }
      final url = storageService.getProductImageUrlForWidth(
        path,
        StorageService.detailImageWidth,
      );
      if (url.isNotEmpty) imageAlts[url] = alt;
    }
    // The list/card media source: the primary (lowest `sort_order`)
    // image at the DETAIL budget — the same URL string the gallery
    // resolves for this photo (audit 2026-09-21: minting the primary at
    // the card budget gave ONE photo two cache keys, so every product
    // opened from the grid was fetched/stored/decoded twice). Surfaces
    // bound their own decode — grid cards pass `cacheWidth: 420` — so
    // the only cost is a slightly larger grid payload, in exchange for
    // one cache entry per photo. Null when no usable image exists, so
    // every card keeps its swatch-only fallback.
    final primaryImage = imagePaths.isEmpty
        ? null
        : storageService.getProductImageUrlForWidth(
            imagePaths.first,
            StorageService.detailImageWidth,
          );

    final ratingRaw = row['rating'];
    final rating = ratingRaw is num ? ratingRaw.toDouble() : 0.0;

    return Product(
      id: id,
      name: name,
      category: category,
      price: Money(basePrice),
      oldPrice: oldPrice == null ? null : Money(oldPrice),
      // imageColor is a placeholder fallback — only used when images empty.
      imageColor: _placeholderImageColor,
      imageAsset: primaryImage,
      images: imageUrls,
      imageAlts: imageAlts,
      description: optString(row, 'description'),
      composition: optString(row, 'composition'),
      care: optString(row, 'care'),
      widthCm: optInt(row, 'width_cm'),
      gsm: optInt(row, 'gsm'),
      sellByLength: safeBool(row, 'sell_by_length'),
      minCutMeters: optDouble(row, 'min_cut_meters'),
      origin: optString(row, 'origin'),
      sizes: sizeSet.toList()..sort(),
      colors: colorSet.toList()..sort(),
      colorName: optString(row, 'color_name'),
      stock: stockMap,
      remnants: remnantKeys,
      rating: rating,
      reviewCount: safeInt(row, 'review_count'),
      variantPrices: variantPriceMap,
    );
  }

  /// Serializes a [Product] to JSON for SharedPreferences.
  ///
  /// Covers every [Product] field so [decode] restores the product exactly —
  /// including the derived `images`/`sizes`/`colors`/`stock` the row mapper
  /// produces.
  static Map<String, Object?> encode(Product p) => {
        'id': p.id,
        'name': p.name,
        'category': p.category,
        'price': p.price.minorUnits,
        'oldPrice': p.oldPrice?.minorUnits,
        'imageColor': p.imageColor,
        'imageAsset': p.imageAsset,
        'images': p.images,
        'imageAlts': p.imageAlts,
        'description': p.description,
        'composition': p.composition,
        'care': p.care,
        'widthCm': p.widthCm,
        'gsm': p.gsm,
        'sellByLength': p.sellByLength,
        'minCutMeters': p.minCutMeters,
        'origin': p.origin,
        'sizes': p.sizes,
        'colors': p.colors,
        'colorName': p.colorName,
        'stock': p.stock,
        'variantPrices': {
          for (final e in p.variantPrices.entries) e.key: e.value.minorUnits,
        },
        'remnants': p.remnants.toList(),
        'rating': p.rating,
        'reviewCount': p.reviewCount,
      };

  /// Restores a [Product] written by [encode].
  ///
  /// Missing keys fall back to the same defaults [fromRow] uses, so caches
  /// written by older builds still decode. Total decode (audit P2): a
  /// corrupt/tampered cache entry degrades field-by-field instead of
  /// throwing; entries without a usable `id` return null so callers skip
  /// them.
  static Product? decode(Map<Object?, Object?> raw) {
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    // Total decode: mistyped cache values degrade instead of throwing
    // (one bad entry never fails the whole restore).
    List<String> optStrList(Object? v) =>
        v is List ? v.whereType<String>().toList() : const [];
    final priceRaw = raw['price'];
    final oldPriceRaw = raw['oldPrice'];
    final imageColorRaw = raw['imageColor'];
    final ratingRaw = raw['rating'];
    final reviewRaw = raw['reviewCount'];
    return Product(
        id: id,
        name: safeString(raw, 'name'),
        category: safeString(raw, 'category'),
        price: Money(priceRaw is num ? priceRaw.toInt() : 0),
        oldPrice: oldPriceRaw is num ? Money((oldPriceRaw).toInt()) : null,
        imageColor: imageColorRaw is num
            ? imageColorRaw.toInt()
            : _placeholderImageColor,
        imageAsset: optString(raw, 'imageAsset'),
        images: optStrList(raw['images']),
        // Older caches predate alt text — missing key decodes to empty.
        imageAlts: safeMap(raw['imageAlts']).map(
          (k, v) => MapEntry(k, v is String ? v : ''),
        )..removeWhere((_, alt) => alt.isEmpty),
        description: optString(raw, 'description'),
        composition: optString(raw, 'composition'),
        care: optString(raw, 'care'),
        widthCm: optInt(raw, 'widthCm'),
        gsm: optInt(raw, 'gsm'),
        sellByLength: safeBool(raw, 'sellByLength'),
        minCutMeters: optDouble(raw, 'minCutMeters'),
        origin: optString(raw, 'origin'),
        sizes: optStrList(raw['sizes']),
        colors: optStrList(raw['colors']),
        colorName: optString(raw, 'colorName'),
        stock: safeMap(raw['stock']).map(
          (k, v) => MapEntry(k, v is num ? v.toInt() : 0),
        ),
        // Older caches predate variant prices — missing key decodes to
        // empty (catalog-price fallback, same as a null override).
        variantPrices: safeMap(raw['variantPrices']).map(
          (k, v) => MapEntry(k, Money(v is num ? v.toInt() : 0)),
        )..removeWhere((_, money) => money.minorUnits <= 0),
        // Older caches predate remnants — missing key decodes to empty.
        remnants: optStrList(raw['remnants']).toSet(),
        rating: ratingRaw is num ? ratingRaw.toDouble() : 0.0,
        reviewCount: reviewRaw is num ? reviewRaw.toInt() : 0);
  }

  /// Maps product rows to [Product], skipping rows without a usable
  /// id/name (audit P2) — the shared loop for the list, related, and
  /// single-row paths so all three decode identically.
  static List<Product> listFromRows(
    Iterable<dynamic> rows, {
    required StorageService storageService,
  }) {
    final result = <Product>[];
    for (final row in rows) {
      final variantsRaw = row['product_variants'];
      final variants = variantsRaw is List
          ? variantsRaw.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      final product = ProductCodec.fromRow(
        row as Map<String, dynamic>,
        variants,
        storageService: storageService,
      );
      // Rows without a usable id/name are skipped, not fatal (audit P2).
      if (product != null) result.add(product);
    }
    return result;
  }
}

/// Codec for flash-sale rows from the `get_active_flash_sales` RPC.
///
/// All parsing is total: rows without a usable `product_id`, or without a
/// discount percent in the valid 1..100 range, return `null` (callers skip
/// them) instead of fabricating a fallback percent. A bad row never throws
/// into the cubit.
extension FlashSaleCodec on FlashSale {
  static FlashSale? fromRow(Map<String, dynamic> row) {
    final productId = row['product_id'];
    if (productId is! String || productId.isEmpty) return null;

    final discountRaw = row['discount_pct'] ?? row['discountPct'];
    final int? discountPct;
    if (discountRaw is int) {
      discountPct = discountRaw;
    } else if (discountRaw is num) {
      discountPct = discountRaw.toInt();
    } else if (discountRaw is String) {
      discountPct = int.tryParse(discountRaw.trim());
    } else {
      discountPct = null;
    }
    if (discountPct == null || discountPct < 1 || discountPct > 100) {
      return null;
    }

    final endsRaw = row['ends_at'] ?? row['endsAt'] ?? row['end_at'];
    final endsAt = endsRaw is DateTime
        ? endsRaw
        : (endsRaw is String ? DateTime.tryParse(endsRaw) : null);

    final idRaw = row['id'];
    return FlashSale(
      productId: productId,
      discountPct: discountPct,
      endsAt: endsAt,
      id: idRaw is String ? idRaw : '',
    );
  }
}
