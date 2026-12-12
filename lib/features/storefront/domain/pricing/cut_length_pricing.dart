import '../../../../core/entities/money.dart';
import '../../../../core/entities/product.dart';
import '../entities/flash_sale.dart';

/// Fallback sample-checkout flag (migration 077, live on staging).
/// Sample and metered checkout unlock independently: the server prices
/// sample lines at `sample_price_minor` and validates metered cuts
/// against the fabric contract, so the client gates each path on its
/// own flag instead of one shared kill-switch. The live value is
/// server-driven via [ServerCheckoutCapabilities] (P1-18); this const
/// is only the compile-time fallback used when the fetch has not
/// landed (offline first frame, config fetch failure, pre-DI tests).
const bool serverSampleCheckoutEnabled = true;

/// Fallback metered-checkout flag. See [serverSampleCheckoutEnabled].
const bool serverMeteredCheckoutEnabled = true;

/// One wholesale tier: at/above [minMeters] of cut length the server
/// applies [discountPercent] off the per-meter price.
typedef WholesaleTier = ({double minMeters, int discountPercent});

/// Cut-length and wholesale pricing (Wave C).
///
/// Domain-level, owner-tunable constants: change the tier table here to
/// adjust the B2B discount ladder without touching widget or cubit code.
/// All money math stays in [Money] minor units — no `double` arithmetic
/// ever multiplies prices.

/// Fallback wholesale discount ladder for cut-length orders. The
/// FIRST matching (highest) tier whose threshold the ordered meters
/// satisfy wins. Ordered descending by threshold. This is the
/// compile-time fallback (P1-18): the live ladder is server-driven
/// via [ServerCheckoutCapabilities], seeded from `app_config` by
/// migration 096, and the checkout RPC stays the pricing authority —
/// these values only drive client estimates and UI gating.
const List<WholesaleTier> kWholesaleTiers = [
  (minMeters: 25.0, discountPercent: 10),
  (minMeters: 10.0, discountPercent: 5),
];

/// Server-driven checkout capabilities (P1-18): the sample/metered
/// checkout switches and the wholesale tier ladder, resolved from the
/// `app_config` key/value table (`RemoteConfigService.values`).
///
/// [ServerCheckoutCapabilities.fallback] mirrors the pre-P1-18
/// compile-time constants exactly, so a failed or not-yet-landed
/// fetch degrades to the old behavior instead of locking shoppers
/// out of checkout paths the server already supports.
class ServerCheckoutCapabilities {
  const ServerCheckoutCapabilities({
    required this.sampleCheckoutEnabled,
    required this.meteredCheckoutEnabled,
    required this.tiers,
  });

  /// Compile-time defaults: both paths enabled, the 25m/10m ladder.
  static const fallback = ServerCheckoutCapabilities(
    sampleCheckoutEnabled: serverSampleCheckoutEnabled,
    meteredCheckoutEnabled: serverMeteredCheckoutEnabled,
    tiers: kWholesaleTiers,
  );

  /// `app_config` keys (seeded by migration 096, repo-only until the
  /// owner applies it live).
  static const sampleCheckoutEnabledKey = 'sample_checkout_enabled';
  static const meteredCheckoutEnabledKey = 'metered_checkout_enabled';
  static const wholesaleTiersKey = 'wholesale_tiers';

  final bool sampleCheckoutEnabled;
  final bool meteredCheckoutEnabled;

  /// Wholesale ladder, ordered descending by threshold (the order
  /// [tierDiscountPercent] scans).
  final List<WholesaleTier> tiers;

  /// Resolve from raw `app_config` string values. Each field falls
  /// back independently: a missing/invalid flag keeps its compile-
  /// time default, and a malformed tier string rejects the whole
  /// ladder (a half-parsed ladder could undercharge against the
  /// server's own validation at checkout).
  factory ServerCheckoutCapabilities.fromConfigValues(
      Map<String, String> values) {
    return ServerCheckoutCapabilities(
      sampleCheckoutEnabled: _parseBool(
          values[sampleCheckoutEnabledKey], fallback.sampleCheckoutEnabled),
      meteredCheckoutEnabled: _parseBool(
          values[meteredCheckoutEnabledKey], fallback.meteredCheckoutEnabled),
      tiers: _parseTiers(values[wholesaleTiersKey]) ?? fallback.tiers,
    );
  }

  /// Discount percent this capability set applies at [meters].
  int discountPercentAt(double meters) =>
      tierDiscountPercent(meters, tiers: tiers);

  static bool _parseBool(String? raw, bool fallbackValue) {
    if (raw == null) return fallbackValue;
    final value = raw.trim().toLowerCase();
    if (value == 'true') return true;
    if (value == 'false') return false;
    return fallbackValue;
  }

  /// Parses the `wholesale_tiers` wire format: comma-separated
  /// `meters:percent` pairs (`'25:10,10:5'`). Returns null on any
  /// malformed entry so the caller falls back as a whole.
  static List<WholesaleTier>? _parseTiers(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final tiers = <WholesaleTier>[];
    for (final entry in raw.split(',')) {
      final parts = entry.trim().split(':');
      if (parts.length != 2) return null;
      final meters = double.tryParse(parts[0].trim());
      final percent = int.tryParse(parts[1].trim());
      if (meters == null || !meters.isFinite || meters <= 0) return null;
      if (percent == null || percent < 0 || percent > 100) return null;
      tiers.add((minMeters: meters, discountPercent: percent));
    }
    if (tiers.isEmpty) return null;
    tiers.sort((a, b) => b.minMeters.compareTo(a.minMeters));
    return tiers;
  }
}

/// The discount percentage that applies at [meters] of cut length,
/// 0 when no tier is reached. [tiers] defaults to the compile-time
/// fallback ladder; server-driven callers pass
/// [ServerCheckoutCapabilities.tiers].
int tierDiscountPercent(double meters,
    {List<WholesaleTier> tiers = kWholesaleTiers}) {
  for (final tier in tiers) {
    if (meters >= tier.minMeters) return tier.discountPercent;
  }
  return 0;
}

/// Wave 1 shared pricing contract (AUD-001/AUD-002/P1-12) — the ONE
/// resolver mirrored by `create_checkout_order_unchecked_098` and locked
/// by `test/fixtures/wave1_pricing_fixture.json`:
/// resolved base = wholesale list ?? variant override ?? catalog base
/// (see [Product.effectivePriceFor] / [Product.meteredBasePriceFor]).
/// Flash stacks on that base; the metered ladder stacks on flash.
/// All math is integer minor units; percents clamp to 0..100.
int _clampPct(int pct) => pct < 0 ? 0 : (pct > 100 ? 100 : pct);

/// Resolved unit/per-meter base in minor units for one line.
int resolveBaseMinor({
  int? wholesaleMinor,
  int? overrideMinor,
  required int baseMinor,
}) =>
    wholesaleMinor ?? overrideMinor ?? baseMinor;

/// Fixed discounted unit price: `base * (100 - flash) / 100` TRUNCATED.
/// Line total = this unit × quantity everywhere (display, cart,
/// checkout estimate, order-item `unit_price`, charged subtotal).
int fixedDiscountedUnitMinor(int baseMinor, int flashPct) =>
    baseMinor * (100 - _clampPct(flashPct)) ~/ 100;

/// Metered DISPLAYED per-meter price (truncated, display only):
/// `base * (100 - flash) * (100 - tier) / 10000`. Never multiplied back
/// into a total — the combined line total below is authoritative
/// (P1-12: displayed ≠ line/meters in general).
int meteredDisplayedPerMeterMinor(int baseMinor, int flashPct, int tierPct) =>
    baseMinor *
    (100 - _clampPct(flashPct)) *
    (100 - _clampPct(tierPct)) ~/
    10000;

/// Metered combined line total, rounded half-up ONCE:
/// `base * (100-flash) * (100-tier) * snappedTenths * quantity / 100000`.
int meteredCombinedLineMinor({
  required int baseMinor,
  required int flashPct,
  required int tierPct,
  required int snappedTenths,
  required int quantity,
}) {
  final numerator = baseMinor *
      (100 - _clampPct(flashPct)) *
      (100 - _clampPct(tierPct)) *
      snappedTenths *
      quantity;
  return (numerator + 50000) ~/ 100000;
}

/// Deterministic flash winner for [productId] among ACTIVE [sales]:
/// highest `discountPct`, then earliest `endsAt` (nulls last), then
/// smallest `id` — the same ordering the server applies at checkout.
FlashSale? selectFlashSale(List<FlashSale> sales, String productId) {
  FlashSale? best;
  for (final sale in sales) {
    if (sale.productId != productId) continue;
    if (best == null || _flashSaleBeats(sale, best)) best = sale;
  }
  return best;
}

bool _flashSaleBeats(FlashSale candidate, FlashSale current) {
  if (candidate.discountPct != current.discountPct) {
    return candidate.discountPct > current.discountPct;
  }
  final candidateEnd = candidate.endsAt;
  final currentEnd = current.endsAt;
  if (candidateEnd != null && currentEnd != null) {
    final byEnd = candidateEnd.compareTo(currentEnd);
    if (byEnd != 0) return byEnd < 0;
  } else if (candidateEnd != null) {
    return true;
  } else if (currentEnd != null) {
    return false;
  }
  return candidate.id.compareTo(current.id) < 0;
}

/// Discount percent of [selectFlashSale], or 0 when no sale applies.
int selectFlashDiscountPct(List<FlashSale> sales, String productId) =>
    selectFlashSale(sales, productId)?.discountPct ?? 0;

/// Per-meter price after the wholesale tier discount, in minor units
/// (integer truncation — the client never rounds the customer's price
/// up by a fraction).
Money tieredPerMeterPrice(Money basePerMeter, double meters,
    {List<WholesaleTier> tiers = kWholesaleTiers}) {
  final pct = tierDiscountPercent(meters, tiers: tiers);
  if (pct == 0) return basePerMeter;
  return Money(basePerMeter.minorUnits * (100 - pct) ~/ 100);
}

/// Line total for a metered cut: per-meter price × meters × quantity,
/// computed in minor units. [meters] sits on the 0.5 m grid, so
/// `minorUnits × meters` is at most a half-minor-unit fraction away
/// from an integer, and rounding lands on exact minor units.
///
/// NOTE: the result is whole *minor* units, not whole major units —
/// 39950 × 2.5 = 99875, i.e. 998.75 EGP. Rendering it must therefore
/// keep the piasters ([Money.format] does); truncating to whole pounds
/// would display less than the `line_total` submitted at checkout.
/// Applies a tier discount once to the complete line total.
Money meteredLineTotalWithTier(
  Money basePerMeter,
  double meters,
  int discountPercent, {
  int quantity = 1,
  int flashPct = 0,
}) {
  final meterTenths = (meters * 10).round();
  return Money(meteredCombinedLineMinor(
    baseMinor: basePerMeter.minorUnits,
    flashPct: flashPct,
    tierPct: discountPercent,
    snappedTenths: meterTenths,
    quantity: quantity,
  ));
}

/// Cut-length/sample pricing for a cart line.
///
/// Lives in the feature domain (not on [CartItem] itself) so the core
/// entity keeps its zero-bloat fixed-size contract while the storefront
/// layers the metered and sample semantics on top.
extension CartItemPricing on CartItem {
  /// Ordered cut length in meters, or null for fixed-size lines.
  /// The variant-length string ('2.5') already carries the meters —
  /// same contract the checkout RPC reads.
  double? get cutMeters =>
      product.sellByLength ? double.tryParse(length) : null;

  /// Resolved undiscounted base for this line (Wave 1):
  /// wholesale list ?? variant override ?? catalog base. Metered lines
  /// resolve the active `1m` variant of the chosen color; fixed lines
  /// resolve the exact chosen size+color. Sample lines keep the fixed
  /// server sample price (client estimate stays zero below).
  Money get resolvedBasePrice => cutMeters != null
      ? product.meteredBasePriceFor(color)
      : product.effectivePriceFor(color, length);

  /// DISPLAYED tiered (and flash-discounted) per-meter price, or null
  /// for fixed-size / sample lines. Display only — never multiplied
  /// into a total (P1-12); [effectiveLineTotalWithTiers] is
  /// authoritative and is what checkout submits as `line_total`.
  Money? get effectivePerMeterPrice =>
      effectivePerMeterPriceWithTiers(kWholesaleTiers);

  /// [effectivePerMeterPrice] priced off an explicit ladder (the
  /// server-driven [ServerCheckoutCapabilities.tiers] at checkout).
  Money? effectivePerMeterPriceWithTiers(List<WholesaleTier> tiers,
      {int flashPct = 0}) {
    final meters = cutMeters;
    if (meters == null) return null;
    return Money(meteredDisplayedPerMeterMinor(
      resolvedBasePrice.minorUnits,
      flashPct,
      tierDiscountPercent(meters, tiers: tiers),
    ));
  }

  /// Client-side estimate of the line total used for cart/checkout
  /// display: zero for sample lines (server prices them at the fixed
  /// swatch price — flash never applies), metered combined math for
  /// sell-by-length lines, flash-truncated fixed math otherwise. All
  /// paths price off [resolvedBasePrice]. The server totals remain
  /// authoritative.
  Money get effectiveLineTotal => effectiveLineTotalWithTiers(kWholesaleTiers);

  /// [effectiveLineTotal] priced off an explicit ladder (the
  /// server-driven [ServerCheckoutCapabilities.tiers] at checkout).
  Money effectiveLineTotalWithTiers(List<WholesaleTier> tiers,
      {int flashPct = 0}) {
    if (sample) return Money.zero;
    final meters = cutMeters;
    if (meters == null) {
      return Money(
          fixedDiscountedUnitMinor(resolvedBasePrice.minorUnits, flashPct) *
              quantity);
    }
    return meteredLineTotalWithTier(
      resolvedBasePrice,
      meters,
      tierDiscountPercent(meters, tiers: tiers),
      quantity: quantity,
      flashPct: flashPct,
    );
  }
}
