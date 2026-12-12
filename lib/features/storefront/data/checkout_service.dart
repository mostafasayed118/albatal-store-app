import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/data/address_codec.dart';
import '../../../../core/entities/address.dart';
import '../../../../core/entities/money.dart';
import '../../../../core/entities/order.dart';
import '../../../../core/entities/product.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/result.dart';
import '../../../../core/utils/safe_parse.dart';
import '../../../../shared/services/logger.dart';
import '../../../../shared/services/remote_config_service.dart';
import '../../payments/payments.dart';
import '../domain/entities/flash_sale.dart';
import '../domain/entities/pending_order.dart';
import '../domain/pricing/cut_length_pricing.dart';
import '../domain/repositories/checkout_repository.dart';

/// Server-authoritative checkout service.
///
/// Implements [CheckoutRepository] by calling the
/// `create_checkout_order` PostgreSQL RPC (migration 013) directly
/// via the Supabase client. The RPC is `SECURITY DEFINER` so it
/// bypasses RLS, authenticates the user via `auth.uid()`, and runs
/// the entire order creation in a single atomic transaction.
///
/// The client never sends price, shipping, total, or user id — only
/// product/variant identifiers, quantities, the address snapshot,
/// and an idempotency key. All money is computed server-side.
class CheckoutService implements CheckoutRepository {
  CheckoutService({
    required SupabaseClient client,
    RemoteConfigService? remoteConfig,
    Future<List<FlashSale>> Function()? flashSalesFetcher,
  })  : _client = client,
        _remoteConfig = remoteConfig,
        _flashSalesFetcher = flashSalesFetcher;

  final SupabaseClient _client;

  /// Server-driven capability source (P1-18): the `app_config`
  /// snapshot behind the sample/metered gates and the wholesale
  /// ladder estimates this service sends for server validation.
  /// Null (tests, pre-DI) resolves to
  /// [ServerCheckoutCapabilities.fallback] — the exact pre-P1-18
  /// compile-time behavior.
  final RemoteConfigService? _remoteConfig;

  /// Fresh active flash sales at order time (Wave 1, AUD-002): wired
  /// at the composition root to the catalog repository so the metered
  /// `line_total` estimates submitted for server cross-check mirror
  /// the server's own deterministic selection. Null (tests, pre-DI)
  /// means no flash source is wired and estimates carry no discount.
  final Future<List<FlashSale>> Function()? _flashSalesFetcher;

  /// Last SUCCESSFUL flash fetch in this service's lifetime (null =
  /// flash state unknown). Correction 4: a failed refresh may proceed
  /// only when this cache proves no cart product is flash-affected;
  /// otherwise checkout stops before the RPC (see [placeOrder]).
  List<FlashSale>? _lastKnownFlashSales;

  ServerCheckoutCapabilities get _capabilities => _remoteConfig == null
      ? ServerCheckoutCapabilities.fallback
      : ServerCheckoutCapabilities.fromConfigValues(_remoteConfig.values);

  /// Minor-unit extractor for server-computed money fields.
  ///
  /// JSON numbers arrive as `int` or integral `double`; fractional,
  /// negative, or non-finite values yield null so the caller fails closed.
  int? _minorUnits(Object? value) {
    if (value is int) return value >= 0 ? value : null;
    if (value is num &&
        value.isFinite &&
        value >= 0 &&
        value == value.roundToDouble()) {
      return value.toInt();
    }
    return null;
  }

  /// Create a pending order via the `create_checkout_order` RPC.
  ///
  /// The server validates prices, checks stock, calculates shipping
  /// from the configured shipping-zone logic, decrements stock, and
  /// inserts the order + items — all in one transaction. The returned
  /// [PendingOrder] carries the server-computed totals (the source
  /// of truth, never overridden client-side).
  @override
  Future<Result<PendingOrder>> placeOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required Address? address,
    String? couponCode,
    String? idempotencyKey,
  }) async {
    // 077 (+P1-18): the server prices sample lines and validates
    // metered cuts, so each path is gated on its own capability flag
    // — never on one shared switch. The flags (and the wholesale
    // ladder below) now resolve from `app_config` via the remote
    // config snapshot, falling back to the compile-time constants
    // when no fetch has landed. A line type the server cannot price
    // fails closed here before any RPC goes out; the RPC itself
    // remains the pricing authority.
    final capabilities = _capabilities;
    final hasSample = items.any((item) => item.sample);
    final hasMetered = items.any((item) => item.cutMeters != null);
    if ((hasSample && !capabilities.sampleCheckoutEnabled) ||
        (hasMetered && !capabilities.meteredCheckoutEnabled)) {
      return const Failure(
        AppError('This checkout option is not available',
            code: kCheckoutFailedCode),
      );
    }
    // Wave 1 (AUD-002): resolve each product's active flash percent
    // once per order with the server's deterministic selection.
    final flashByProduct = <String, int>{};
    final flashFetcher = _flashSalesFetcher;
    if (flashFetcher != null) {
      try {
        final sales = await flashFetcher();
        _lastKnownFlashSales = sales;
        for (final item in items) {
          final pct = selectFlashDiscountPct(sales, item.product.id);
          if (pct > 0) flashByProduct[item.product.id] = pct;
        }
      } catch (e, st) {
        // Correction 4: never submit an estimate that can silently
        // diverge from the charge. A failed refresh stops checkout
        // (no RPC call) when the last successful fetch showed a cart
        // product on flash, or when flash state is entirely unknown.
        // It proceeds ONLY when that last successful fetch proves no
        // cart product is flash-affected. Sample lines never take
        // flash server-side, so they cannot be flash-affected.
        Log.e('Flash sales refresh failed', error: e, stackTrace: st);
        final known = _lastKnownFlashSales;
        final affectedIds = {
          for (final item in items)
            if (!item.sample) item.product.id,
        };
        final knownHit = known != null &&
            known.any((s) => affectedIds.contains(s.productId));
        if (known == null || knownHit) {
          return const Failure(AppError(
            'Prices could not be refreshed',
            code: kCheckoutPriceRefreshFailed,
          ));
        }
      }
    }
    try {
      final response = await _client.rpc(
        'create_checkout_order',
        params: {
          // Single source of truth: the enum's serverValue matches the
          // strings the server gates on ('paymob_card' for 035/initiate,
          // 'cod' for COD confirm). Never send display strings.
          'p_payment_method': paymentMethod.serverValue,
          // The 6-key server snapshot (the 5 legacy keys + phone, UX-003)
          // is encoded HERE, in the data layer — the domain port carries
          // a typed [Address] (audit 2026-09-21: no raw Map in the domain
          // contract). The current checkout RPC also requires a bounded
          // recipient/line/city/phone snapshot and validates it server-side.
          'p_address': address == null
              ? <String, dynamic>{}
              : AddressCodec.toSnapshotJson(address),
          'p_items': items.map((item) {
            // P1-18: estimates price off the fetched ladder (fallback
            // when unfetched) so a server-side tier change is what
            // the RPC cross-checks against its own authority values.
            final flashPct = flashByProduct[item.product.id] ?? 0;
            final perMeter = item.effectivePerMeterPriceWithTiers(
                capabilities.tiers,
                flashPct: flashPct);
            return <String, dynamic>{
              'product_id': item.product.id,
              'size': item.length,
              'color': item.color,
              'quantity': item.quantity,
              // Sample lines are flagged so the server prices them
              // at the fixed sample price (migration 077); the
              // wrapper rejects sample lines carrying metered keys.
              if (item.sample) 'sample': true,
              // Metered lines carry the cut meters plus the client
              // estimate so the server can cross-check; when the
              // wholesale tier dropped the per-meter price, the
              // discounted value rides along as `tiered_price`
              // (minor units) for server-side validation.
              if (item.cutMeters case final meters?) ...{
                'meters': meters,
                'line_total': item
                    .effectiveLineTotalWithTiers(capabilities.tiers,
                        flashPct: flashPct)
                    .minorUnits,
                // Submitted only when a discount actually moved the
                // displayed per-meter price off the resolved base —
                // the server compares it against its combined value.
                if (perMeter != null && perMeter != item.resolvedBasePrice)
                  'tiered_price': perMeter.minorUnits,
              },
            };
          }).toList(),
          // §8: only sent when a coupon validated — the pre-049 RPC
          // would reject an unknown parameter, so absence == compatibility.
          if (couponCode != null) 'p_coupon_code': couponCode,
          if (idempotencyKey != null) 'p_idempotency_key': idempotencyKey,
        },
      );

      // Total decode (audit P2): the RPC is server-authoritative, but a
      // malformed payload must degrade to a user-safe Failure instead of
      // throwing a TypeError into the catch-all below. Fail closed on a
      // missing order id or expiry — a half-decoded order would corrupt
      // the payment hand-off.
      final data = safeMap(response);
      final orderId = safeString(data, 'order_id');
      final expiresAt = safeDateTime(data, 'expires_at');
      final subtotal = _minorUnits(data['subtotal']);
      final shipping = _minorUnits(data['shipping']);
      final total = _minorUnits(data['total']);
      if (orderId.isEmpty ||
          expiresAt == null ||
          subtotal == null ||
          shipping == null ||
          total == null) {
        Log.e('Checkout RPC malformed payload', category: LogCategory.error);
        return const Failure(
            AppError('Checkout failed', code: kCheckoutFailedCode));
      }
      return Success(PendingOrder(
        orderId: orderId,
        subtotal: Money(subtotal),
        shipping: Money(shipping),
        total: Money(total),
        expiresAt: expiresAt,
        status: OrderStatus.fromName(
            safeString(data, 'status', fallback: 'pending')),
        isIdempotentRetry: safeBool(data, 'idempotent'),
      ));
    } on PostgrestException catch (e, st) {
      // Never surface Postgrest text verbatim (can leak SQL/URLs).
      // Allowlist-map known safe signals; everything else collapses to
      // the generic message (Paymob-service pattern). Detail stays in
      // logs with cause/stack.
      Log.e('Checkout RPC failed', error: e, stackTrace: st);
      final outcome = _userMessageForPostgrest(e);
      return Failure(AppError(outcome.message,
          cause: e, stackTrace: st, code: outcome.code));
    } catch (e, st) {
      // Never interpolate the raw exception: transport failures can carry
      // internal URLs and secrets that must not reach the UI (audit P1).
      Log.e('Checkout failed', error: e, stackTrace: st);
      return Failure(AppError('Checkout failed',
          cause: e, stackTrace: st, code: kCheckoutFailedCode));
    }
  }

  /// Allowlist-map of Postgrest failures to user-safe messages.
  ///
  /// The RPC raises server-side; only explicitly recognized signals get
  /// specific copy — unknown codes/messages collapse to generic
  /// 'Checkout failed' so SQL/URL internals never reach the UI.
  ///
  /// Every outcome carries [kCheckoutFailedCode]: all three messages are
  /// app-authored English, so the page can localize via the code instead
  /// of matching the literal (audit: `message == 'Checkout failed'`
  /// silently reverted the screen to English on any copy edit).
  ({String message, String code}) _userMessageForPostgrest(
      PostgrestException e) {
    final code = (e.code ?? '').toUpperCase();
    final msg = e.message.toLowerCase();
    // Known safe signals (keep tiny; expand only with server contract).
    if (code == '23505' ||
        msg.contains('duplicate') ||
        msg.contains('already')) {
      return (message: 'Checkout failed', code: kCheckoutFailedCode);
    }
    if (msg.contains('insufficient stock') || msg.contains('out of stock')) {
      return (
        message: 'Some items are out of stock.',
        code: kCheckoutFailedCode
      );
    }
    if (msg.contains('invalid payment method') ||
        msg.contains('unsupported payment')) {
      return (
        message: 'Unsupported payment method.',
        code: kCheckoutFailedCode
      );
    }
    return (message: 'Checkout failed', code: kCheckoutFailedCode);
  }
}
