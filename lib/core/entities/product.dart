import 'package:equatable/equatable.dart';

import 'money.dart';

/// Catalog product (and its cart line).
///
/// Invariants: [price]/[oldPrice] are money values, never floats;
/// [colors] holds VARIANT names the shopper picks (the filter chips and
/// the matcher must read the same list or chips can never match);
/// [imageColor] is a placeholder tint for rows that predate
/// [colorName]; [stock] keys are `'<color>-<length>'` variant ids.
final class Product extends Equatable {
  const Product({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.imageColor,
    this.oldPrice,
    this.imageAsset,
    this.images = const [],
    this.imageAlts = const {},
    this.description,
    this.composition,
    this.care,
    this.origin,
    this.widthCm,
    this.gsm,
    this.sellByLength = false,
    this.minCutMeters,
    this.sizes = const ['1m', '2m', '5m'],
    this.colors = const ['Emerald', 'Gold', 'Ivory'],
    this.colorName,
    this.stock = const {},
    this.remnants = const {},
    this.rating = 0.0,
    this.reviewCount = 0,
    this.wholesalePrice,
    this.variantPrices = const {},
  });

  final String id, name, category;
  final Money price;
  final int imageColor;
  final Money? oldPrice;
  final String? imageAsset, description, composition, care, origin;

  /// Fabric roll width in cm (feature-batch §10), null = not specified.
  final int? widthCm;

  /// Fabric weight in grams per square meter (§10).
  final int? gsm;

  /// When true the shopper picks a custom cut length (0.5 m steps,
  /// clamped to [minCutMeters]) instead of fixed sizes (§10). The
  /// metered line is validated server-side by the 051 proposal.
  final bool sellByLength;
  final double? minCutMeters;
  final List<String> images;

  /// Alt text keyed by the same render URL strings as [imageAsset] /
  /// [images] (`product_images.alt_text`, migration 090). Keyed by URL —
  /// not by index — so a reorder never pairs a caption with the wrong
  /// photo. Empty when no image carries alt text.
  final Map<String, String> imageAlts;
  final List<String> sizes;
  final List<String> colors;

  /// Curated display color name from `products.color_name` (AUD-011,
  /// migration 062). Null when the row does not carry one — filters keep
  /// using the variant-derived [colors]; this is the DB-derived source for
  /// future swatch/filter wiring.
  /// A curated display color name from `products.color_name` (AUD-011,
  /// migration 062). Null when the row does not carry one — filters fall
  /// back to the variant-derived [colors]; this is the DB-curated source
  /// consumed by `CatalogState.availableColors` (audit 2026-09-21 M-03).
  final String? colorName;
  final Map<String, int> stock;

  /// Variant keys (`'<color>-<length>'`, same shape as [stock]) flagged
  /// `is_remnant` in `product_variants` (migration 076).
  ///
  /// Landing sequence (hard requirement): 076 must be APPLIED before a
  /// build carrying the mapper's `is_remnant` select ships — PostgREST
  /// 400s a select on a column that does not exist yet. The empty-set
  /// tolerance below covers only cached/offline rows and hand-built
  /// rows, never a live pre-076 backend.
  final Set<String> remnants;
  final double rating;
  final int reviewCount;

  /// Negotiated B2B unit price for wholesale members (migration 078,
  /// `wholesale_price_lists.price_minor`). Null for every other viewer:
  /// RLS exposes list rows to wholesale members (+ admins) only, so this
  /// field is populated exclusively from an authorized fetch — it can
  /// never leak into the public catalog. The server resolves
  /// `COALESCE(list, override, base)`; the client mirrors the list term
  /// through [effectiveBasePrice] so local estimates match the totals
  /// the checkout RPC validates against.
  final Money? wholesalePrice;

  /// The per-unit price the server charges THIS viewer (078 resolution
  /// order, client-visible terms): the wholesale list price when one was
  /// fetched for a wholesale member, else the catalog price. All client
  /// pricing math must read this — never [price] directly — or metered
  /// checkout fails the server's `line_total` cross-check for wholesale
  /// members on products with a list row.
  Money get effectiveBasePrice => wholesalePrice ?? price;

  /// Per-variant negotiated prices from `product_variants.price_override`
  /// (Wave 1, AUD-001), keyed `'<color>-<size>'` like [stock]. Only
  /// positive overrides are stored; an absent key means "charge the
  /// catalog price for that variant". The server resolves
  /// `COALESCE(wholesale_list, price_override, base_price)` — the client
  /// mirrors it exactly via [effectivePriceFor] / [meteredBasePriceFor]
  /// so the price the customer sees is the price charged.
  final Map<String, Money> variantPrices;

  /// The `price_override` for one exact variant, or null when the row
  /// carries none (server then falls back to [price]).
  Money? overrideFor(String color, String size) =>
      variantPrices['$color-$size'];

  /// Effective unit price for a FIXED variant:
  /// wholesale list ?? exact-variant override ?? catalog price.
  Money effectivePriceFor(String color, String size) =>
      wholesalePrice ?? overrideFor(color, size) ?? price;

  /// Effective per-meter base for a metered cut: wholesale list ??
  /// override of the active `'1m'` variant of [color] ?? catalog price.
  /// The literal `'1m'` mirrors the server's metered lookup exactly
  /// (a product without a `1m` row prices off the catalog price).
  Money meteredBasePriceFor(String color) =>
      wholesalePrice ?? overrideFor(color, '1m') ?? price;

  /// Price shown on variant-less surfaces (grid/related/wishlist/hero/
  /// flash cards): the price of the DEFAULT variant the details screen
  /// opens with (first color × first size; for metered products the
  /// per-meter base of the first color), wholesale list still winning.
  ///
  /// Correction (honest card price): Wave 1 showed the CHEAPEST
  /// override, which advertises a price the opened variant may not
  /// charge — and hides a cheaper base-price variant when the only
  /// override is dearer. The default-variant price is the smaller
  /// honest choice: it is exactly what a shopper tapping the card is
  /// charged until they change the selection, and the flash card
  /// discounts this same value so banner and checkout cannot drift.
  Money get cardPrice {
    final wholesale = wholesalePrice;
    if (wholesale != null) return wholesale;
    if (colors.isEmpty) return price;
    if (sellByLength) return meteredBasePriceFor(colors.first);
    if (sizes.isEmpty) return price;
    return effectivePriceFor(colors.first, sizes.first);
  }

  /// Returns a copy of this product carrying [price] as the wholesale
  /// list price (null clears it). Single-purpose copy point: the core
  /// entity has no general copyWith, and the storefront injects fetched
  /// list prices without re-decoding the whole row.
  Product withWholesalePrice(Money? price) => Product(
        id: id,
        name: name,
        category: category,
        price: this.price,
        oldPrice: oldPrice,
        imageColor: imageColor,
        imageAsset: imageAsset,
        images: images,
        imageAlts: imageAlts,
        description: description,
        composition: composition,
        care: care,
        origin: origin,
        widthCm: widthCm,
        gsm: gsm,
        sellByLength: sellByLength,
        minCutMeters: minCutMeters,
        sizes: sizes,
        colors: colors,
        colorName: colorName,
        stock: stock,
        remnants: remnants,
        rating: rating,
        reviewCount: reviewCount,
        wholesalePrice: price,
        variantPrices: variantPrices,
      );

  int? get discountPercent {
    final original = oldPrice;
    if (original == null || original.minorUnits == 0) return null;
    final pct = ((1 - price.minorUnits / original.minorUnits) * 100).round();
    // Clamp negative discounts (price above oldPrice) to zero — a
    // negative "discount" never displays.
    return pct < 0 ? 0 : pct;
  }

  /// Stock for a specific variant key like "Emerald-2m".
  int stockFor(String color, String length) => stock['$color-$length'] ?? 0;

  /// The variant size that carries metered stock.
  ///
  /// Migration 077 requires sell-by-length products to keep their whole-meter
  /// stock on the `1m` variant (the server re-derives every cut from it).
  /// A legacy catalog without a `1m` row falls back to the first size that
  /// ends in `m`, then to the literal `1m`, so the lookup never throws.
  String get meteredBaselineSize {
    for (final size in sizes) {
      if (size.toLowerCase() == '1m') return size;
    }
    for (final size in sizes) {
      if (size.toLowerCase().endsWith('m')) return size;
    }
    return '1m';
  }

  /// Whole cuts available for [color] at [length].
  ///
  /// Fixed-size products use the direct `color-length` key. Sell-by-length
  /// products store meters on the baseline variant, so the selected cut is
  /// converted to meters and divided into that baseline (rounded down — a
  /// partial cut cannot be sold).
  int availableCuts(String color, String length) {
    if (!sellByLength) return stockFor(color, length);
    final normalized = length.toLowerCase().endsWith('m')
        ? length.substring(0, length.length - 1)
        : length;
    final meters = double.tryParse(normalized) ?? minCutMeters ?? 1.0;
    if (meters <= 0) return 0;
    final availableMeters = stockFor(color, meteredBaselineSize);
    return (availableMeters / meters).floor();
  }

  /// Alt text for a rendered image URL, or null when this product has
  /// none (callers fall back to the product name).
  String? imageAltFor(String? url) {
    if (url == null) return null;
    final alt = imageAlts[url];
    return (alt == null || alt.isEmpty) ? null : alt;
  }

  bool get inStock => stock.values.any((v) => v > 0);

  /// True when at least one flagged remnant variant still has stock.
  /// Unflagged (sold-out) remnants don't badge — no dead-end chips.
  bool get hasRemnant => remnants.any((k) => (stock[k] ?? 0) > 0);

  @override
  List<Object?> get props => [
        id,
        name,
        category,
        price,
        imageColor,
        oldPrice,
        imageAsset,
        images,
        imageAlts,
        description,
        composition,
        care,
        origin,
        widthCm,
        gsm,
        sellByLength,
        minCutMeters,
        sizes,
        colors,
        colorName,
        stock,
        remnants,
        rating,
        reviewCount,
        wholesalePrice,
        variantPrices,
      ];
}

/// A cart line: one product + chosen variant ([color], [length]) and
/// quantity. [key] is the merge identity — adding the same variant
/// twice updates the quantity instead of duplicating the line. Sample/
/// metered lines are flagged, never re-priced client-side.
final class CartItem extends Equatable {
  const CartItem({
    required this.product,
    required this.color,
    required this.length,
    this.quantity = 1,
    this.sample = false,
  });

  final Product product;
  final String color, length;
  final int quantity;

  /// Sample/swatch line (Wave C): a small cut with a fixed low/zero
  /// server price. The flag flows through cart persistence and into
  /// the checkout payload (`sample: true`); server-side price
  /// enforcement is a pending supabase/ follow-up, so clients must
  /// treat the line estimate as zero, never as the catalog price.
  final bool sample;

  CartItem copyWith({int? quantity, bool? sample}) => CartItem(
      product: product,
      color: color,
      length: length,
      quantity: quantity ?? this.quantity,
      sample: sample ?? this.sample);

  String get key =>
      sample ? '${product.id}-$color-sample' : '${product.id}-$color-$length';

  /// Line total = unit price × quantity. For sell-by-length meters and
  /// sample lines, use the storefront `CartItemPricing.effectiveLineTotal`
  /// extension — this stays the plain fixed-size math (zero schema churn
  /// for existing lines).
  Money get lineTotal => product.price * quantity;

  @override
  List<Object?> get props => [product, color, length, quantity, sample];
}
