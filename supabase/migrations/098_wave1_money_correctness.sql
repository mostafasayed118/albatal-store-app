-- 098_wave1_money_correctness.sql — Wave 1 money correctness (repo-only)
-- AUD-001 (override visibility is client-side; server resolution kept),
-- AUD-002 (flash applied server-side), AUD-003 (rate-limit prune),
-- AUD-004 (paid-after-expiry refund review queue), P1-12 (metered
-- truncation-vs-half-up parity), P1-18 server side (capability flags).
--
-- Contents:
--   S1. New unchecked checkout core `..._unchecked_098` = 078 body +
--       capability gates (fail-closed only on gated lines), server-side
--       flash selection, combined metered formula. Wrapper delegates
--       to it; the 078 core stays untouched as rollback target.
--   S2. `rate_limit_take` cleanup by `created_at` (48h horizon).
--   S3. `paymob_refund_reviews` queue + admin RPCs + callback wrapper.
--   S4. Capability seeds (idempotent, behavior-neutral defaults).
--
-- Pricing contract (mirrors test/fixtures/wave1_pricing_fixture.json;
-- resolved base = wholesale list ?? variant override ?? base_price —
-- metered override is the active '1m' variant of the chosen color,
-- fixed override is the exact size+color variant):
--   fixed : unit = trunc(base * (100-flash) / 100); line = unit * qty
--   meter : line = half_up(base*(100-flash)*(100-tier)*tenths*qty/100000)
--           displayed/m = trunc(base*(100-flash)*(100-tier)/10000)
-- Fixture spot-checks: fixed 10001@15% -> 8500 x2 = 17000; metered
-- 39950 tier5 2.5m -> displayed 37952, line 94881 (authoritative);
-- metered 10000 flash20 tier10 25m x2 -> 7200/m, line 360000.
-- Samples keep the fixed swatch price (no flash). Coupon still applies
-- after subtotal+shipping. Premium free shipping unchanged.
--
-- Post-apply checks: \df+ create_checkout_order (wrapper -> _098,
-- _098 ungranted); flash product charges discounted unit; metered
-- tampered line_total -> 'Metered price mismatch'; sample line with
-- sample_checkout_enabled='false' -> 22023; fixed-only cart still
-- checks out with flags off; rate_limits retains current windows;
-- expired-order Paymob success queues one paymob_refund_reviews row.
-- Correction checks: the queue write cancels a still-pending order,
-- sets refund_needed, releases stock once (restored flag) and writes
-- the audit transition in the same transaction, with payment_id
-- populated; a repeat of the same txn+order+paymob_order returns
-- refund_already_queued unchanged, while the same txn for a different
-- order returns refund_txn_conflict (no flag, no queue row, audit row
-- written); approving a review records the order refund and closes
-- the queue row atomically (direct admin_mark_order_refunded does the
-- same), and rejecting requires a note and leaves refund_needed set;
-- list_paymob_refund_reviews('pending') returns rows for an admin and
-- raises 42501 not_admin otherwise; rate-limit prune keeps fresh
-- rows of BOTH short and long windows and deletes only created_at
-- older than 48 hours.
--
-- Rollback: re-point wrapper delegation to _unchecked_078 (one line);
-- rename process_paymob_callback_legacy_098 back is NOT needed if the
-- wrapper is dropped — the 073 wrapper remains reachable by renaming
-- legacy_098 back (reviewed follow-up). Queue table/created_at column
-- stay harmlessly (additive).
--
BEGIN;

-- ─── §1. Tier value guard gains 'wholesale' (046 pattern) ──────
-- Self-service policies need NO change: INSERT still forces
-- 'standard' for new profiles; UPDATE still pins both privileged
-- columns to the existing row, so members cannot self-promote to
-- wholesale — assignment stays admin-only via the RPC below.
ALTER TABLE profiles DROP CONSTRAINT IF EXISTS profiles_membership_tier_check;
ALTER TABLE profiles ADD CONSTRAINT profiles_membership_tier_check
  CHECK (membership_tier IN ('standard', 'premium', 'wholesale'));

-- ─── §2. Admin tier write path widened ──────────────────────────
CREATE OR REPLACE FUNCTION admin_set_membership_tier(
  p_profile_id UUID,
  p_tier TEXT
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  PERFORM assert_admin();

  IF p_tier NOT IN ('standard', 'premium', 'wholesale') THEN
    RAISE EXCEPTION 'invalid_tier' USING ERRCODE = '22023';
  END IF;

  UPDATE profiles
     SET membership_tier = p_tier,
         updated_at = now()
   WHERE id = p_profile_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'profile_not_found' USING ERRCODE = 'P0002';
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION admin_set_membership_tier(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_set_membership_tier(UUID, TEXT) TO authenticated;

-- ─── §3. Wholesale price lists ──────────────────────────────────
-- One negotiated unit price (minor units, > 0 — same convention as
-- base_price) per product for wholesale members. The `tier` column
-- is reserved for future wholesale sub-tiers; the CHECK pins the
-- only value this migration supports.
CREATE TABLE IF NOT EXISTS public.wholesale_price_lists (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  tier TEXT NOT NULL DEFAULT 'wholesale'
    CHECK (tier IN ('wholesale')),
  price_minor INTEGER NOT NULL CHECK (price_minor > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (product_id, tier)
);

COMMENT ON TABLE public.wholesale_price_lists IS
  'B2B (078): negotiated unit prices for wholesale members. '
  'One row per product today; `tier` reserved for sub-tiers.';
COMMENT ON COLUMN public.wholesale_price_lists.price_minor IS
  'Minor-unit unit price replacing base_price for wholesale members. '
  'Resolution: list price ?? variant price_override ?? base_price — '
  'see create_checkout_order_unchecked_098.';

CREATE INDEX IF NOT EXISTS idx_wholesale_price_lists_product
  ON public.wholesale_price_lists (product_id);

-- ─── §4. RLS: wholesale eyes (+ admins) only ────────────────────
-- No INSERT/UPDATE/DELETE policy: authenticated callers get
-- default-deny on writes (admin RPCs below + service_role only).
-- SELECT fails closed for anon (auth.uid() NULL → USING is NULL →
-- denied) and for standard/premium members (0 rows, no leak into
-- the public catalog selects).
ALTER TABLE public.wholesale_price_lists ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "wholesale_price_lists_select_wholesale"
  ON public.wholesale_price_lists;
CREATE POLICY "wholesale_price_lists_select_wholesale"
  ON public.wholesale_price_lists FOR SELECT
  USING (
    (SELECT membership_tier FROM profiles WHERE id = auth.uid()) = 'wholesale'
    OR (SELECT is_admin FROM public.profiles WHERE id = auth.uid()) = true
  );

-- ─── §5. Admin price-list write paths ───────────────────────────
CREATE OR REPLACE FUNCTION admin_upsert_wholesale_price(
  p_product_id UUID,
  p_price_minor INTEGER,
  p_tier TEXT DEFAULT 'wholesale'
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  PERFORM public.assert_admin();

  IF p_tier NOT IN ('wholesale') THEN
    RAISE EXCEPTION 'invalid_tier' USING ERRCODE = '22023';
  END IF;

  IF p_price_minor IS NULL OR p_price_minor <= 0 THEN
    RAISE EXCEPTION 'invalid_price' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM products WHERE id = p_product_id) THEN
    RAISE EXCEPTION 'product_not_found' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO wholesale_price_lists (product_id, tier, price_minor)
  VALUES (p_product_id, p_tier, p_price_minor)
  ON CONFLICT (product_id, tier)
  DO UPDATE SET price_minor = EXCLUDED.price_minor,
                updated_at = now();
END $$;

REVOKE EXECUTE ON FUNCTION admin_upsert_wholesale_price(UUID, INTEGER, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_upsert_wholesale_price(UUID, INTEGER, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION admin_delete_wholesale_price(
  p_product_id UUID,
  p_tier TEXT DEFAULT 'wholesale'
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  PERFORM public.assert_admin();

  DELETE FROM wholesale_price_lists
   WHERE product_id = p_product_id AND tier = p_tier;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'price_not_found' USING ERRCODE = 'P0002';
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION admin_delete_wholesale_price(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION admin_delete_wholesale_price(UUID, TEXT) TO authenticated;

-- ─── §6. New unchecked core: 077 body + wholesale price preference
-- NOT granted to anyone (072 preamble pattern): only the wrapper calls it.
CREATE OR REPLACE FUNCTION public.create_checkout_order_unchecked_098(
  p_payment_method TEXT,
  p_address JSONB,
  p_items JSONB,
  p_idempotency_key TEXT DEFAULT NULL,
  p_coupon_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_user_id      UUID := auth.uid();
  v_order_id     UUID;
  v_subtotal     INTEGER := 0;
  v_shipping     INTEGER := 0;
  v_total        INTEGER := 0;
  v_governorate   TEXT;
  v_expires_at   TIMESTAMPTZ;
  v_item         JSONB;
  v_product_id   UUID;
  v_size         TEXT;
  v_color        TEXT;
  v_quantity     INTEGER;
  v_unit_price   INTEGER;
  v_product_name TEXT;
  v_variant_id   UUID;
  v_stock        INTEGER;
  v_existing_id      UUID;
  v_existing_status  TEXT;
  v_existing_subtotal INTEGER;
  v_existing_shipping INTEGER;
  v_existing_total    INTEGER;
  v_existing_expires    TIMESTAMPTZ;
  v_existing_coupon_discount INTEGER;
  v_order_items_to_insert JSONB := '[]'::JSONB;
  v_is_cod       BOOLEAN;
  v_coupon_id     UUID;
  v_coupon_discount INTEGER := 0;
  -- 077 additions:
  v_is_sample    BOOLEAN;
  v_sample_price INTEGER;
  v_sample_count INTEGER := 0;
  v_sample_max   INTEGER;
  v_meters       NUMERIC;
  v_snapped      NUMERIC;
  v_snapped_tenths INTEGER;
  v_min_cut      NUMERIC;
  v_max_cut      NUMERIC;
  v_base_per_meter INTEGER;
  v_tier_pct     INTEGER;
  v_tiered_per_meter INTEGER;
  v_expected_total BIGINT;
  v_client_total INTEGER;
  v_client_tiered INTEGER;
  v_need         INTEGER;
  v_sell_by_length BOOLEAN;
  -- 078 additions:
  v_tier         TEXT;
  -- 098 additions:
  v_sample_enabled  BOOLEAN;
  v_metered_enabled BOOLEAN;
  v_tiers_raw       TEXT;
  v_tier_meters     NUMERIC[] := ARRAY[]::NUMERIC[];
  v_tier_pcts       INTEGER[] := ARRAY[]::INTEGER[];
  v_tiers_malformed BOOLEAN := false;
  v_entry           TEXT;
  v_parts           TEXT[];
  v_t_meters        NUMERIC;
  v_t_pct           INTEGER;
  v_best_tier_meters NUMERIC;
  v_tier_i          INTEGER;
  v_flash_pct       INTEGER := 0;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  -- 078 (D2): caller tier resolves once per order. NULL (missing
  -- profile row) is treated as non-wholesale — fail closed.
  SELECT membership_tier INTO v_tier FROM profiles WHERE id = v_user_id;

  -- 098 (P1-18 server): capability flags + wholesale ladder parse once
  -- per order. Missing/invalid flags stay NULL here and fail CLOSED
  -- only when a gated line appears (plain fixed lines never blocked).
  SELECT CASE lower(btrim(value)) WHEN 'true' THEN true
           WHEN 'false' THEN false ELSE NULL END
    INTO v_sample_enabled FROM public.app_config
   WHERE key = 'sample_checkout_enabled';
  SELECT CASE lower(btrim(value)) WHEN 'true' THEN true
           WHEN 'false' THEN false ELSE NULL END
    INTO v_metered_enabled FROM public.app_config
   WHERE key = 'metered_checkout_enabled';
  SELECT value INTO v_tiers_raw FROM public.app_config
   WHERE key = 'wholesale_tiers';
  IF v_tiers_raw IS NULL OR btrim(v_tiers_raw) = '' THEN
    v_tiers_malformed := true;
  ELSE
    FOREACH v_entry IN ARRAY string_to_array(v_tiers_raw, ',') LOOP
      v_parts := string_to_array(btrim(v_entry), ':');
      IF array_length(v_parts, 1) IS DISTINCT FROM 2 THEN
        v_tiers_malformed := true;
        EXIT;
      END IF;
      BEGIN
        v_t_meters := btrim(v_parts[1])::NUMERIC;
        v_t_pct := btrim(v_parts[2])::INTEGER;
      EXCEPTION WHEN OTHERS THEN
        v_tiers_malformed := true;
        EXIT;
      END;
      IF v_t_meters IS NULL OR v_t_meters <= 0
         OR v_t_pct IS NULL OR v_t_pct < 0 OR v_t_pct > 100 THEN
        v_tiers_malformed := true;
        EXIT;
      END IF;
      v_tier_meters := array_append(v_tier_meters, v_t_meters);
      v_tier_pcts := array_append(v_tier_pcts, v_t_pct);
    END LOOP;
    IF NOT v_tiers_malformed AND array_length(v_tier_meters, 1) IS NULL THEN
      v_tiers_malformed := true;
    END IF;
  END IF;

  IF p_payment_method IS NULL OR p_payment_method = '' THEN
    RAISE EXCEPTION 'Payment method is required';
  END IF;

  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Cart is empty';
  END IF;

  IF p_address IS NULL
     OR COALESCE(p_address->>'recipient', '') = ''
     OR COALESCE(p_address->>'line', '') = ''
     OR COALESCE(p_address->>'city', '') = '' THEN
    RAISE EXCEPTION 'A valid shipping address is required';
  END IF;

  v_governorate := p_address->>'city';

  -- Pricing keys: fail closed when the owner has not seeded them.
  SELECT value::INTEGER INTO v_sample_price FROM public.app_config
    WHERE key = 'sample_price_minor';
  IF NOT FOUND OR v_sample_price IS NULL OR v_sample_price <= 0 THEN
    RAISE EXCEPTION 'Sample pricing is not configured' USING ERRCODE = '22023';
  END IF;
  SELECT value::INTEGER INTO v_sample_max FROM public.app_config
    WHERE key = 'sample_max_per_order';
  IF NOT FOUND OR v_sample_max IS NULL OR v_sample_max < 1 THEN
    RAISE EXCEPTION 'Sample pricing is not configured' USING ERRCODE = '22023';
  END IF;
  SELECT value::NUMERIC INTO v_max_cut FROM public.app_config
    WHERE key = 'cut_max_meters';
  IF NOT FOUND OR v_max_cut IS NULL OR v_max_cut < 0.5 THEN
    RAISE EXCEPTION 'Metered checkout is not configured' USING ERRCODE = '22023';
  END IF;

  -- Idempotency: return existing order if key matches (066 verbatim).
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id, status::TEXT, subtotal, shipping, total, expires_at, coupon_discount_minor
      INTO v_existing_id, v_existing_status, v_existing_subtotal,
           v_existing_shipping, v_existing_total, v_existing_expires,
           v_existing_coupon_discount
      FROM orders
      WHERE idempotency_key = p_idempotency_key
        AND user_id = v_user_id;

    IF FOUND THEN
      RETURN jsonb_build_object(
        'order_id',   v_existing_id,
        'subtotal',   v_existing_subtotal,
        'shipping',   v_existing_shipping,
        'total',      v_existing_total,
        'status',     v_existing_status,
        'expires_at', v_existing_expires,
        'idempotent', true,
        'coupon_discount_minor', COALESCE(v_existing_coupon_discount, 0)
      );
    END IF;
  END IF;

  -- Validate items, read DB prices, check stock.
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    v_product_id := (v_item->>'product_id')::UUID;
    v_size       := v_item->>'size';
    v_color      := v_item->>'color';
    v_quantity   := (v_item->>'quantity')::INTEGER;

    IF v_quantity IS NULL OR v_quantity <= 0 THEN
      RAISE EXCEPTION 'Invalid quantity for item %/%', v_size, v_color;
    END IF;

    -- String comparison (no ::boolean cast): garbage values fail closed
    -- in the wrapper, and anything but the literal 'true' is plain here.
    v_is_sample := COALESCE(v_item->>'sample', 'false') = 'true';

    IF v_is_sample THEN
      -- 098 (P1-18): sample lines fail closed unless explicitly enabled.
      IF v_sample_enabled IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Sample checkout is not available'
          USING ERRCODE = '22023';
      END IF;
      -- ─── Sample branch (077 verbatim; 078: fixed swatch price for
      -- every tier — samples are not discounted) ──────────────
      IF v_quantity <> 1 THEN
        RAISE EXCEPTION 'Sample lines allow quantity 1'
          USING ERRCODE = '22023';
      END IF;
      v_sample_count := v_sample_count + 1;
      IF v_sample_count > v_sample_max THEN
        RAISE EXCEPTION 'Too many sample lines in one order'
          USING ERRCODE = '22023';
      END IF;

      SELECT p.name INTO v_product_name
        FROM products p
        WHERE p.id = v_product_id AND p.is_active = true;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found: %', v_product_id;
      END IF;

      -- Any active variant of the same color proves the color exists
      -- and donates one unit of stock; prefer the '1m' baseline row
      -- so metered roll stock stays the single source of truth.
      SELECT pv.id, pv.stock
        INTO v_variant_id, v_stock
        FROM product_variants pv
        WHERE pv.product_id = v_product_id
          AND pv.color = v_color
          AND pv.is_active = true
        ORDER BY (pv.size = '1m') DESC
        LIMIT 1;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Variant not found: %/% for product %',
          v_size, v_color, v_product_id;
      END IF;
      IF v_stock < 1 THEN
        RAISE EXCEPTION 'Insufficient stock for % (%/%). Available: %',
          v_product_name, v_size, v_color, v_stock;
      END IF;

      v_unit_price := v_sample_price;
      v_need := 1;
      v_subtotal := v_subtotal + v_unit_price;

    ELSIF v_item ? 'meters' THEN
      -- 098 (P1-18): metered lines fail closed unless enabled with a
      -- well-formed wholesale ladder.
      IF v_metered_enabled IS DISTINCT FROM true
         OR v_tiers_malformed
         OR array_length(v_tier_meters, 1) IS NULL THEN
        RAISE EXCEPTION 'Metered checkout is not configured'
          USING ERRCODE = '22023';
      END IF;
      -- ─── Metered branch ─────────────────────────────────
      -- Both casts live inside the guard: non-numeric input fails
      -- closed with a 22023 instead of leaking a 22P02 cast error.
      -- The size string is the same contract the client parses with
      -- double.tryParse; cross-check it against the meters key.
      BEGIN
        v_meters := (v_item->>'meters')::NUMERIC;
        IF v_size IS NULL OR v_size::NUMERIC <> v_meters THEN
          v_meters := NULL;
        END IF;
      EXCEPTION WHEN OTHERS THEN
        v_meters := NULL;
      END;
      IF v_meters IS NULL THEN
        RAISE EXCEPTION 'Invalid meters for item %/%', v_size, v_color
          USING ERRCODE = '22023';
      END IF;

      -- 078 (D3): wholesale list price becomes the per-meter base for
      -- wholesale members; the meter ladder below still stacks on top.
      SELECT COALESCE(wpl.price_minor, pv.price_override, p.base_price),
             p.name, p.sell_by_length,
             COALESCE(p.min_cut_meters, 0.5)
        INTO v_base_per_meter, v_product_name, v_sell_by_length, v_min_cut
        FROM products p
        LEFT JOIN product_variants pv
          ON pv.product_id = p.id
         AND pv.size = '1m'
         AND pv.color = v_color
         AND pv.is_active = true
        LEFT JOIN wholesale_price_lists wpl
          ON wpl.product_id = p.id
         AND wpl.tier = 'wholesale'
         AND v_tier = 'wholesale'
        WHERE p.id = v_product_id AND p.is_active = true;
      IF NOT FOUND OR v_product_name IS NULL THEN
        RAISE EXCEPTION 'Product not found: %', v_product_id;
      END IF;
      IF NOT COALESCE(v_sell_by_length, false) THEN
        RAISE EXCEPTION 'Metered checkout is not available for this order'
          USING ERRCODE = '22023';
      END IF;
      IF v_base_per_meter IS NULL THEN
        RAISE EXCEPTION 'Metered cut requires a 1m stock variant (%/%)',
          v_size, v_color USING ERRCODE = '22023';
      END IF;
      IF v_meters < v_min_cut OR v_meters > v_max_cut THEN
        RAISE EXCEPTION 'Cut length % m is outside %–% m for %',
          v_meters, v_min_cut, v_max_cut, v_product_name
          USING ERRCODE = '22023';
      END IF;

      -- 098 (AUD-002): deterministic flash winner for this product.
      SELECT fs.discount_pct INTO v_flash_pct
        FROM public.flash_sales fs
       WHERE fs.product_id = v_product_id
         AND fs.is_active
         AND now() BETWEEN fs.starts_at AND fs.ends_at
       ORDER BY fs.discount_pct DESC, fs.ends_at ASC, fs.id ASC
       LIMIT 1;
      v_flash_pct := COALESCE(v_flash_pct, 0);

      -- Authoritative grid snap (0.5 m) + wholesale tier mirror.
      -- 098 (P1-18): ladder comes from app_config, highest satisfied
      -- threshold wins regardless of wire order.
      v_snapped := ROUND(v_meters * 2) / 2;
      v_snapped_tenths := (v_snapped * 10)::INTEGER;
      v_tier_pct := 0;
      v_best_tier_meters := NULL;
      FOR v_tier_i IN 1 .. array_length(v_tier_meters, 1) LOOP
        IF v_snapped >= v_tier_meters[v_tier_i]
           AND (v_best_tier_meters IS NULL
                OR v_tier_meters[v_tier_i] > v_best_tier_meters) THEN
          v_best_tier_meters := v_tier_meters[v_tier_i];
          v_tier_pct := v_tier_pcts[v_tier_i];
        END IF;
      END LOOP;
      -- Integer division truncates like Dart `~/` (displayed per-meter).
      v_tiered_per_meter :=
        v_base_per_meter * (100 - v_flash_pct) * (100 - v_tier_pct) / 10000;
      -- Combined line total, half-up ONCE (+50000/100000): the
      -- authoritative total mirrored by the client resolver (P1-12).
      -- BIGINT cast: base*80*90*tenths*qty exceeds int4 for ordinary
      -- bulk orders (10000*80*90*250*2 = 3.6e10); the first operand
      -- widens the whole chain (found by test_098 execution, P3).
      v_expected_total :=
        (v_base_per_meter::BIGINT * (100 - v_flash_pct) * (100 - v_tier_pct)
          * v_snapped_tenths * v_quantity + 50000) / 100000;

      -- Client-submitted totals are cross-checked, never trusted;
      -- non-integer input counts as a mismatch (22023), not a 22P02.
      BEGIN
        v_client_total := (v_item->>'line_total')::INTEGER;
        v_client_tiered := CASE WHEN v_item ? 'tiered_price'
          THEN (v_item->>'tiered_price')::INTEGER ELSE NULL END;
      EXCEPTION WHEN OTHERS THEN
        RAISE EXCEPTION 'Metered price mismatch for %', v_product_name
          USING ERRCODE = '22023';
      END;
      IF v_client_total IS NULL OR v_client_total <> v_expected_total THEN
        RAISE EXCEPTION 'Metered price mismatch for %', v_product_name
          USING ERRCODE = '22023';
      END IF;
      IF v_client_tiered IS NOT NULL
         AND v_client_tiered <> v_tiered_per_meter THEN
        RAISE EXCEPTION 'Metered price mismatch for %', v_product_name
          USING ERRCODE = '22023';
      END IF;

      SELECT pv.id, pv.stock INTO v_variant_id, v_stock
        FROM product_variants pv
        WHERE pv.product_id = v_product_id
          AND pv.size = '1m'
          AND pv.color = v_color
          AND pv.is_active = true;
      -- Whole-meter tracking: CEIL never oversells a fractional remainder.
      v_need := CEIL(v_snapped * v_quantity)::INTEGER;
      IF v_stock < v_need THEN
        RAISE EXCEPTION 'Insufficient stock for % (%/%). Available: % m',
          v_product_name, v_size, v_color, v_stock;
      END IF;

      v_unit_price := v_tiered_per_meter;
      v_size := v_snapped::TEXT;
      v_subtotal := v_subtotal + v_expected_total;

    ELSE
      -- ─── Plain fixed-size branch ────────────────────────
      -- 078 (D4): wholesale members resolve the list price first;
      -- all other tiers resolve exactly as 066/077 did.
      SELECT pv.id, pv.stock,
             COALESCE(wpl.price_minor, pv.price_override, p.base_price),
             p.name
        INTO v_variant_id, v_stock, v_unit_price, v_product_name
        FROM product_variants pv
        JOIN products p ON p.id = pv.product_id
        LEFT JOIN wholesale_price_lists wpl
          ON wpl.product_id = p.id
         AND wpl.tier = 'wholesale'
         AND v_tier = 'wholesale'
        WHERE pv.product_id = v_product_id
          AND pv.size = v_size
          AND pv.color = v_color
          AND pv.is_active = true
          AND p.is_active = true;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Variant not found: %/% for product %', v_size, v_color, v_product_id;
      END IF;

      IF v_stock < v_quantity THEN
        RAISE EXCEPTION 'Insufficient stock for % (%/%). Available: %',
          v_product_name, v_size, v_color, v_stock;
      END IF;

      -- 098 (AUD-002): flash discounts the resolved unit (truncated);
      -- the discounted unit is what is stored and charged.
      SELECT fs.discount_pct INTO v_flash_pct
        FROM public.flash_sales fs
       WHERE fs.product_id = v_product_id
         AND fs.is_active
         AND now() BETWEEN fs.starts_at AND fs.ends_at
       ORDER BY fs.discount_pct DESC, fs.ends_at ASC, fs.id ASC
       LIMIT 1;
      v_flash_pct := COALESCE(v_flash_pct, 0);
      v_unit_price := v_unit_price * (100 - v_flash_pct) / 100;

      v_need := v_quantity;
      v_subtotal := v_subtotal + (v_unit_price * v_quantity);
    END IF;

    v_order_items_to_insert := v_order_items_to_insert || jsonb_build_array(
      jsonb_build_object(
        'variant_id',   v_variant_id,
        'product_id',   v_product_id,
        'product_name', v_product_name,
        'size',         v_size,
        'color',        v_color,
        'unit_price',   v_unit_price,
        'quantity',     v_quantity,
        'need',         v_need
      )
    );
  END LOOP;

  -- Shipping, premium perk, coupon, expiry, profile (066 verbatim).
  -- 078 (D5): the free-shipping perk stays premium-only; wholesale
  -- changes goods pricing, not shipping — reviewer-tunable.
  v_shipping := calculate_shipping_fee(v_governorate, v_subtotal);

  IF (SELECT membership_tier FROM profiles WHERE id = v_user_id) = 'premium' THEN
    v_shipping := 0;
  END IF;

  v_total    := v_subtotal + v_shipping;

  IF p_coupon_code IS NOT NULL AND btrim(p_coupon_code) <> '' THEN
    SELECT c.id, c.discount_minor
      INTO v_coupon_id, v_coupon_discount
      FROM coupons c
     WHERE upper(trim(c.code)) = upper(trim(p_coupon_code))
       AND c.active
       AND (c.expires_at IS NULL OR c.expires_at > now())
     LIMIT 1;

    IF NOT FOUND THEN
      v_coupon_id := NULL;
      v_coupon_discount := 0;
    END IF;

    v_total := GREATEST(v_total - v_coupon_discount, 0);
  END IF;

   v_expires_at := now() + interval '15 minutes';

   INSERT INTO profiles (id, full_name, phone)
   VALUES (v_user_id, '', '')
   ON CONFLICT (id) DO NOTHING;

   BEGIN
    INSERT INTO orders (
      user_id, status, subtotal, shipping, total,
      payment_method, address_snapshot,
      idempotency_key, expires_at, placed_at,
      coupons_id, coupon_discount_minor
    ) VALUES (
      v_user_id, 'pending'::order_status, v_subtotal, v_shipping, v_total,
      p_payment_method, p_address,
      p_idempotency_key, v_expires_at, now(),
      v_coupon_id, v_coupon_discount
    )
    RETURNING id INTO v_order_id;

  EXCEPTION WHEN unique_violation THEN
    SELECT id, status::TEXT, subtotal, shipping, total, expires_at, coupon_discount_minor
      INTO v_existing_id, v_existing_status, v_existing_subtotal,
           v_existing_shipping, v_existing_total, v_existing_expires,
           v_existing_coupon_discount
      FROM orders
      WHERE idempotency_key = p_idempotency_key
        AND user_id = v_user_id;

    RETURN jsonb_build_object(
      'order_id',   v_existing_id,
      'subtotal',   v_existing_subtotal,
      'shipping',   v_existing_shipping,
      'total',      v_existing_total,
      'status',     v_existing_status,
       'expires_at', v_existing_expires,
       'idempotent', true,
       'coupon_discount_minor', COALESCE(v_existing_coupon_discount, 0)
    );
  END;

  -- Insert order items + decrement stock by the collected `need`
  -- (quantity for plain lines, 1 for samples, CEIL meters for cuts).
  FOR v_item IN SELECT * FROM jsonb_array_elements(v_order_items_to_insert) LOOP
    v_variant_id := (v_item->>'variant_id')::UUID;
    v_product_id := (v_item->>'product_id')::UUID;
    v_product_name := v_item->>'product_name';
    v_size := v_item->>'size';
    v_color := v_item->>'color';
    v_unit_price := (v_item->>'unit_price')::INTEGER;
    v_quantity := (v_item->>'quantity')::INTEGER;
    v_need := (v_item->>'need')::INTEGER;

    INSERT INTO order_items (
      order_id, product_id, variant_id,
      product_name, size, color,
      unit_price, quantity
    ) VALUES (
      v_order_id, v_product_id, v_variant_id,
      v_product_name, v_size, v_color,
      v_unit_price, v_quantity
    );

    UPDATE product_variants
      SET stock = stock - v_need
      WHERE id = v_variant_id
        AND stock >= v_need;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Stock race: insufficient stock for % (%/%)',
        v_product_name, v_size, v_color;
    END IF;
  END LOOP;

  DELETE FROM cart_items WHERE user_id = v_user_id;

  v_is_cod := p_payment_method ILIKE '%cash%'
           OR p_payment_method ILIKE '%cod%';

  IF v_is_cod THEN
    INSERT INTO payments (order_id, user_id, method, amount, status)
      VALUES (v_order_id, v_user_id, 'cash_on_delivery', v_total, 'pending');
  END IF;

  RETURN jsonb_build_object(
    'order_id',   v_order_id,
    'subtotal',   v_subtotal,
    'shipping',   v_shipping,
    'total',      v_total,
    'status',     'pending',
    'expires_at', v_expires_at,
    'idempotent', false,
    'coupon_discount_minor', v_coupon_discount
  );
END;
$$;

-- Fail closed: nobody calls the core directly (072 pattern).
REVOKE ALL ON FUNCTION public.create_checkout_order_unchecked_098(TEXT, JSONB, JSONB, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated, service_role;

-- ─── §7. Wrapper: 077 body verbatim, delegates to 078 ──────
-- The 077 core stays in place untouched as the one-line rollback target.
CREATE OR REPLACE FUNCTION public.create_checkout_order(
  p_payment_method TEXT,
  p_address JSONB,
  p_items JSONB,
  p_idempotency_key TEXT DEFAULT NULL,
  p_coupon_code TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_method TEXT;
  v_item JSONB;
  v_quantity TEXT;
  v_result JSONB;
  v_expires_at TIMESTAMPTZ;
  v_phone_digits TEXT;
BEGIN
  IF auth.uid() IS NOT NULL THEN
    IF NOT public.rate_limit_take('init:checkout', 10, 60) THEN
      RAISE EXCEPTION 'Too many checkouts' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_payment_method IS NULL
     OR p_payment_method NOT IN ('cod', 'card', 'paymob_card', 'instapay') THEN
    RAISE EXCEPTION 'Invalid payment method' USING ERRCODE = '22023';
  END IF;
  v_method := CASE WHEN p_payment_method = 'card' THEN 'paymob_card' ELSE p_payment_method END;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0
     OR jsonb_array_length(p_items) > 50
     OR octet_length(p_items::TEXT) > 100000 THEN
    RAISE EXCEPTION 'Invalid cart payload' USING ERRCODE = '22023';
  END IF;

  -- sell_by_length products MUST go through the metered contract
  -- (or a sample line); plain fixed-size lines for them stay rejected.
  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_items) item
    CROSS JOIN LATERAL (
      SELECT lower(btrim(item->>'product_id')) AS raw_id,
             regexp_replace(lower(btrim(item->>'product_id')), '[^0-9a-f]', '', 'g') AS hex_id
    ) input_id
    JOIN products p
      ON p.id = CASE
           WHEN input_id.raw_id ~* '^[{}0-9a-f-]+$'
             AND char_length(input_id.hex_id) = 32
           THEN (
             substring(input_id.hex_id FROM 1 FOR 8) || '-' ||
             substring(input_id.hex_id FROM 9 FOR 4) || '-' ||
             substring(input_id.hex_id FROM 13 FOR 4) || '-' ||
             substring(input_id.hex_id FROM 17 FOR 4) || '-' ||
             substring(input_id.hex_id FROM 21 FOR 12)
           )::UUID
           ELSE NULL
         END
    WHERE p.sell_by_length
      AND NOT (item ? 'meters'
               OR COALESCE(item->>'sample', 'false') = 'true')
  ) THEN
    RAISE EXCEPTION 'Metered checkout is not available'
      USING ERRCODE = '22023';
  END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    IF jsonb_typeof(v_item) <> 'object' THEN
      RAISE EXCEPTION 'Invalid cart item' USING ERRCODE = '22023';
    END IF;
    v_quantity := v_item ->> 'quantity';
    IF v_quantity IS NULL OR v_quantity !~ '^[0-9]+$'
       OR (v_quantity::INTEGER < 1 OR v_quantity::INTEGER > 99) THEN
      RAISE EXCEPTION 'Invalid cart quantity' USING ERRCODE = '22023';
    END IF;
    -- Per-line key gating (replaces the 072/074 blanket rejection):
    -- sample lines carry ONLY the sample flag; metered lines carry
    -- meters + line_total (+ optional tiered_price); plain lines
    -- carry none of the four keys.
    IF COALESCE(v_item->>'sample', 'false') = 'true' THEN
      IF v_item ? 'meters' OR v_item ? 'line_total'
         OR v_item ? 'tiered_price' THEN
        RAISE EXCEPTION 'Invalid sample line' USING ERRCODE = '22023';
      END IF;
    ELSIF v_item ? 'sample' THEN
      -- Key present but not literal true: fail closed (no ::boolean
      -- cast, so garbage can never coerce).
      RAISE EXCEPTION 'Invalid sample flag' USING ERRCODE = '22023';
    ELSIF v_item ? 'meters' THEN
      IF v_item ? 'sample' OR NOT (v_item ? 'line_total') THEN
        RAISE EXCEPTION 'Invalid metered line' USING ERRCODE = '22023';
      END IF;
    ELSIF v_item ? 'line_total' OR v_item ? 'tiered_price' THEN
      RAISE EXCEPTION 'Metered checkout is not available for this order'
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF p_idempotency_key IS NOT NULL
     AND (char_length(p_idempotency_key) < 1 OR char_length(p_idempotency_key) > 128) THEN
    RAISE EXCEPTION 'Invalid idempotency key' USING ERRCODE = '22023';
  END IF;
  v_phone_digits := regexp_replace(
    COALESCE(btrim(p_address ->> 'phone'), ''), '[^0-9]', '', 'g');
  IF p_address IS NULL
     OR octet_length(p_address::TEXT) > 4096
     OR COALESCE(btrim(p_address ->> 'recipient'), '') = ''
     OR char_length(btrim(p_address ->> 'recipient')) > 120
     OR COALESCE(btrim(p_address ->> 'line'), '') = ''
     OR char_length(btrim(p_address ->> 'line')) > 240
     OR COALESCE(btrim(p_address ->> 'city'), '') = ''
     OR char_length(btrim(p_address ->> 'city')) > 80
     OR COALESCE(btrim(p_address ->> 'phone'), '') = ''
     OR char_length(btrim(p_address ->> 'phone')) > 32
     OR btrim(p_address ->> 'phone') !~ '^\+?[0-9][0-9 ()-]{6,30}$'
     OR char_length(v_phone_digits) < 8
     OR char_length(v_phone_digits) > 15 THEN
    RAISE EXCEPTION 'A valid shipping address with phone is required'
      USING ERRCODE = '22023';
  END IF;

  -- 098: delegate to the Wave-1 core. The 078 core stays in place
  -- untouched as the one-line rollback target.
  v_result := public.create_checkout_order_unchecked_098(
    v_method,
    p_address,
    p_items,
    p_idempotency_key,
    p_coupon_code
  );

  IF COALESCE((v_result ->> 'total')::INTEGER, 0) <= 0 THEN
    RAISE EXCEPTION 'Checkout total must be greater than zero'
      USING ERRCODE = '22023';
  END IF;

  IF v_method = 'instapay'
     AND COALESCE(v_result ->> 'idempotent', 'false') <> 'true'
     AND NULLIF(v_result ->> 'order_id', '') IS NOT NULL THEN
    v_expires_at := now() + interval '24 hours';
    UPDATE public.orders
       SET expires_at = v_expires_at
      WHERE id = (v_result ->> 'order_id')::UUID
        AND status = 'pending';
    v_result := jsonb_set(v_result, '{expires_at}', to_jsonb(v_expires_at), true);
  END IF;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_checkout_order(TEXT, JSONB, JSONB, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_checkout_order(TEXT, JSONB, JSONB, TEXT, TEXT) TO authenticated;

-- ─── §8. Capability seeds (096 values, behavior-neutral) ───────
INSERT INTO public.app_config (key, value) VALUES
  ('sample_checkout_enabled', 'true'),
  ('metered_checkout_enabled', 'true'),
  ('wholesale_tiers', '25:10,10:5')
ON CONFLICT (key) DO NOTHING;

-- ─── §9. AUD-003: rate-limit cleanup in wall-clock units ───────
-- window_id units differ per caller window, so no single window_id
-- threshold can spare fresh rows of longer-window buckets (the 070
-- prune deleted them). `created_at` is written once at row creation
-- (ON CONFLICT updates never touch it) and every window is <= 24h,
-- so a 48h created_at horizon can never delete a live counter.
ALTER TABLE public.rate_limits
  ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT now();
CREATE INDEX IF NOT EXISTS idx_rate_limits_created_at
  ON public.rate_limits (created_at);

CREATE OR REPLACE FUNCTION public.rate_limit_take(
  p_bucket TEXT,
  p_limit INTEGER,
  p_window_seconds INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_window BIGINT := extract(epoch FROM now())::BIGINT / greatest(p_window_seconds, 1);
  v_bucket TEXT;
  v_allowed BOOLEAN;
BEGIN
  IF p_bucket IS NULL OR length(p_bucket) > 200
     OR p_bucket !~ '^(acct|init|proof|cb|validate_coupon):[A-Za-z0-9:._-]+$'
     OR p_limit IS NULL OR p_limit < 1 OR p_limit > 1000
     OR p_window_seconds IS NULL OR p_window_seconds < 1
     OR p_window_seconds > 86400 THEN
    RETURN false;
  END IF;

  v_bucket := CASE
    WHEN auth.uid() IS NOT NULL THEN split_part(p_bucket, ':', 1) || ':' || auth.uid()::TEXT
    ELSE p_bucket
  END;

  INSERT INTO public.rate_limits (bucket, window_id, count)
  VALUES (v_bucket, v_window, 1)
  ON CONFLICT (bucket, window_id)
  DO UPDATE SET count = public.rate_limits.count + 1
  WHERE public.rate_limits.count < p_limit;
  v_allowed := found;

  IF random() < 0.01 THEN
    DELETE FROM public.rate_limits
     WHERE created_at < now() - interval '48 hours';
  END IF;
  RETURN v_allowed;
END;
$$;

REVOKE ALL ON FUNCTION public.rate_limit_take(TEXT, INTEGER, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rate_limit_take(TEXT, INTEGER, INTEGER) TO authenticated, service_role;

-- ─── §10. AUD-004: paid-after-expiry manual refund review ──────
CREATE TABLE IF NOT EXISTS public.paymob_refund_reviews (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  paymob_txn_id   TEXT NOT NULL UNIQUE,
  paymob_order_id TEXT,
  payment_id      UUID REFERENCES public.payments(id) ON DELETE SET NULL,
  order_id        UUID REFERENCES public.orders(id) ON DELETE SET NULL,
  user_id         UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount_cents    INTEGER NOT NULL CHECK (amount_cents >= 0),
  currency        TEXT NOT NULL DEFAULT 'EGP',
  reason          TEXT NOT NULL CHECK (reason IN (
                    'paid_after_expiry', 'amount_mismatch', 'currency_mismatch')),
  status          TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
                    'pending', 'approved', 'rejected')),
  reviewed_by     UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at     TIMESTAMPTZ,
  review_note     TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.paymob_refund_reviews IS
  'Wave 1 (AUD-004): Paymob captures that arrived after order expiry. '
  'Manual refund-review queue only — no automatic refund, payment is '
  'never marked paid from this path. Admins read/review via RPCs.';

ALTER TABLE public.paymob_refund_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.paymob_refund_reviews FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.list_paymob_refund_reviews(
  p_status TEXT DEFAULT NULL
)
RETURNS SETOF public.paymob_refund_reviews
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.assert_admin();
  IF p_status IS NOT NULL AND p_status NOT IN ('pending', 'approved', 'rejected') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
    SELECT * FROM public.paymob_refund_reviews
     WHERE p_status IS NULL OR status = p_status
     ORDER BY created_at DESC;
END $$;

REVOKE EXECUTE ON FUNCTION public.list_paymob_refund_reviews(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_paymob_refund_reviews(TEXT) TO authenticated;

-- Correction 1 (queue closure): recording an order refund also closes
-- every still-pending refund-review row for that order, in the same
-- transaction — queue state and order refund state are one manual
-- state, never two that can disagree. Body = migration 089 verbatim
-- plus the closure UPDATE. The closure runs before the idempotent
-- early return so a repeat recording still closes rows queued after
-- a first pass; any later RAISE in this function rolls the whole
-- transaction back, closure included.
CREATE OR REPLACE FUNCTION public.admin_mark_order_refunded(
  p_order_id UUID,
  p_note TEXT DEFAULT NULL
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_status        public.order_status;
  v_refund_needed BOOLEAN;
BEGIN
  PERFORM public.assert_admin();

  SELECT status, refund_needed
    INTO v_status, v_refund_needed
    FROM public.orders
   WHERE id = p_order_id
     FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'order not found' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.paymob_refund_reviews
     SET status       = 'approved',
         reviewed_by  = auth.uid(),
         reviewed_at  = now(),
         review_note  = COALESCE(
                          NULLIF(btrim(COALESCE(p_note, '')), ''),
                          review_note),
         updated_at   = now()
   WHERE order_id = p_order_id
     AND status = 'pending';

  -- Idempotent: recording the same refund twice is a no-op.
  IF v_status = 'refunded' THEN
    RETURN;
  END IF;

  IF v_status NOT IN ('paid', 'processing', 'shipped', 'delivered')
     AND NOT (v_status = 'cancelled' AND COALESCE(v_refund_needed, false))
  THEN
    RAISE EXCEPTION 'order % cannot be refunded from status %',
      p_order_id, v_status
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.orders
     SET status        = 'refunded',
         refund_needed = false,
         refund_note   = NULLIF(btrim(COALESCE(p_note, '')), '')
   WHERE id = p_order_id;

  UPDATE public.payments
     SET status = 'refunded'
   WHERE order_id = p_order_id
     AND status = 'success';
END;
$$;

REVOKE ALL ON FUNCTION public.admin_mark_order_refunded(UUID, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_mark_order_refunded(UUID, TEXT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.review_paymob_refund_review(
  p_id UUID,
  p_status TEXT,
  p_note TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin UUID := auth.uid();
  v_row   public.paymob_refund_reviews%ROWTYPE;
BEGIN
  PERFORM public.assert_admin();
  IF p_status NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = '22023';
  END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 2000 THEN
    RAISE EXCEPTION 'invalid_note' USING ERRCODE = '22023';
  END IF;
  -- Rejection is a deliberate dismissal of a captured payment: it
  -- must carry a note, and it never clears orders.refund_needed —
  -- only recording the refund itself (below / mark-refunded path)
  -- resolves the order side.
  IF p_status = 'rejected'
     AND NULLIF(btrim(COALESCE(p_note, '')), '') IS NULL THEN
    RAISE EXCEPTION 'reject_note_required' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_row FROM public.paymob_refund_reviews
   WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'review_not_found' USING ERRCODE = 'P0002';
  END IF;
  IF v_row.status <> 'pending' THEN
    RAISE EXCEPTION 'review_already_reviewed' USING ERRCODE = '22023';
  END IF;

  -- Approval records the refund through the order path, which closes
  -- this queue row atomically (see admin_mark_order_refunded above):
  -- the UPDATE below then stamps the reviewer's fields on the same
  -- row. A non-refundable order raises here and the whole review
  -- rolls back — the row stays pending, never half-approved.
  IF p_status = 'approved' AND v_row.order_id IS NOT NULL THEN
    PERFORM public.admin_mark_order_refunded(v_row.order_id, p_note);
  END IF;

  UPDATE public.paymob_refund_reviews
     SET status = p_status,
         reviewed_by = v_admin,
         reviewed_at = now(),
         review_note = NULLIF(btrim(p_note), ''),
         updated_at = now()
   WHERE id = p_id;

  RETURN jsonb_build_object(
    'ok', true, 'code', p_status,
    'id', p_id, 'order_id', v_row.order_id
  );
END $$;

REVOKE EXECUTE ON FUNCTION public.review_paymob_refund_review(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_paymob_refund_review(UUID, TEXT, TEXT) TO authenticated;

-- Callback wrapper (073 pattern): rename the 073 wrapper aside, then
-- intercept expiry captures before delegating everything else to it.
DO $$
BEGIN
  IF to_regprocedure('public.process_paymob_callback_legacy_098(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)') IS NULL THEN
    IF to_regprocedure('public.process_paymob_callback(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)') IS NOT NULL THEN
      ALTER FUNCTION public.process_paymob_callback(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)
        RENAME TO process_paymob_callback_legacy_098;
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.process_paymob_callback_legacy_098(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.process_paymob_callback(
  p_paymob_order_id TEXT,
  p_paymob_txn_id   TEXT,
  p_amount_cents    INTEGER,
  p_currency        TEXT,
  p_success         BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_payment       RECORD;
  v_order         RECORD;
  v_existing      RECORD;
  v_reason        TEXT;
  v_old_status    TEXT;
  v_expected_curr TEXT DEFAULT 'EGP';
  v_currency      TEXT;
BEGIN
  -- FOR UPDATE locks the matched payment row until commit: a
  -- concurrent DELETE (which must lock the same row and would
  -- otherwise SET NULL the queue FK) cannot interleave between this
  -- match and the queue INSERT below, so payment_id is populated
  -- from a row that provably still exists in this transaction.
  SELECT id, order_id, user_id, status
    INTO v_payment
    FROM public.payments
   WHERE paymob_order_id = p_paymob_order_id
   LIMIT 1
     FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'unmapped_payment');
  END IF;

  SELECT id, status, expires_at, total
    INTO v_order
    FROM public.orders
   WHERE id = v_payment.order_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'order_not_found');
  END IF;

  -- Expiry capture check: still pending past expiry, or already
  -- cancelled by the expiry worker (025: pending -> cancelled).
  IF (v_order.status = 'pending'
      OR v_order.status = 'cancelled')
     AND v_order.expires_at IS NOT NULL
     AND v_order.expires_at <= now() THEN
    IF NOT COALESCE(p_success, false) THEN
      -- Terminal failure after expiry: nothing captured, nothing to
      -- queue; acknowledge so the provider stops retrying.
      RETURN jsonb_build_object(
        'ok', true, 'code', 'expired_payment_failed',
        'order_id', v_order.id
      );
    END IF;

    v_currency := upper(btrim(COALESCE(p_currency, 'EGP')));
    IF p_amount_cents IS NULL OR p_amount_cents <> v_order.total THEN
      v_reason := 'amount_mismatch';
    ELSIF v_currency <> v_expected_curr THEN
      v_reason := 'currency_mismatch';
    ELSE
      v_reason := 'paid_after_expiry';
    END IF;

    -- Serialize deliveries of the SAME provider transaction (any
    -- order): the identity check + insert below must be atomic with
    -- respect to a concurrent retry of this txn, or two deliveries
    -- could both pass the check and race the UNIQUE constraint.
    PERFORM pg_advisory_xact_lock(
      hashtext('paymob_refund:' || p_paymob_txn_id));

    -- Identity-checked duplicate handling: the UNIQUE(paymob_txn_id)
    -- constraint is the backstop, this SELECT is the contract.
    SELECT order_id, paymob_order_id
      INTO v_existing
      FROM public.paymob_refund_reviews
     WHERE paymob_txn_id = p_paymob_txn_id
       FOR UPDATE;
    IF FOUND THEN
      IF v_existing.order_id = v_order.id
         AND v_existing.paymob_order_id IS NOT DISTINCT FROM p_paymob_order_id THEN
        -- Same txn, same order, same provider order: already queued.
        -- Change nothing else.
        RETURN jsonb_build_object(
          'ok', true, 'code', 'refund_already_queued',
          'order_id', v_order.id, 'reason', v_reason
        );
      END IF;
      -- Same provider transaction presented for a different order:
      -- never queue it here and never flag this order. The distinct
      -- terminal code (mapped to HTTP 409 by the Edge Function) plus
      -- this audit row keep the conflict visible without mutating
      -- either order.
      PERFORM public.audit_transition(
        'payment', v_payment.id,
        v_payment.status, 'refund_txn_conflict',
        'paymob-callback', 'refund_txn_conflict',
        jsonb_build_object(
          'paymob_txn_id', p_paymob_txn_id,
          'paymob_order_id', p_paymob_order_id,
          'queued_order_id', v_existing.order_id,
          'attempted_order_id', v_order.id));
      RETURN jsonb_build_object(
        'ok', false, 'code', 'refund_txn_conflict',
        'order_id', v_order.id
      );
    END IF;

    INSERT INTO public.paymob_refund_reviews (
      paymob_txn_id, paymob_order_id, payment_id, order_id, user_id,
      amount_cents, currency, reason
    ) VALUES (
      p_paymob_txn_id, p_paymob_order_id, v_payment.id, v_order.id,
      v_payment.user_id,
      COALESCE(p_amount_cents, 0), v_currency, v_reason
    );

    -- Close the order side in the SAME transaction, mirroring the
    -- expiry worker (025 expire_pending_order): release the stock
    -- reservation by flipping `restored` (fires trg_restore_stock_on_item
    -- exactly once per unrestored line — rows the worker already
    -- restored are untouched, so stock can never double-restore),
    -- cancel a still-pending order (an already-cancelled order stays
    -- cancelled), flag the refund, and audit the transition. The
    -- payment row is deliberately NOT marked paid and its status is
    -- left untouched; the queue row carries the captured amount.
    v_old_status := v_order.status::TEXT;

    UPDATE public.order_items
       SET restored = true
     WHERE order_id = v_order.id
       AND restored = false;

    UPDATE public.orders
       SET status = 'cancelled'::order_status,
           refund_needed = true,
           updated_at = now()
     WHERE id = v_order.id
       AND status IN ('pending'::order_status, 'cancelled'::order_status);

    IF v_old_status = 'pending' THEN
      PERFORM public.audit_transition(
        'order', v_order.id,
        'pending', 'cancelled',
        'paymob-callback', 'paid_after_expiry_refund_review',
        jsonb_build_object(
          'paymob_txn_id', p_paymob_txn_id,
          'reason', v_reason,
          'payment_id', v_payment.id));
    END IF;

    RETURN jsonb_build_object(
      'ok', true,
      'code', 'refund_queued',
      'order_id', v_order.id,
      'reason', v_reason
    );
  END IF;

  RETURN public.process_paymob_callback_legacy_098(
    p_paymob_order_id,
    p_paymob_txn_id,
    p_amount_cents,
    p_currency,
    p_success
  );
END;
$$;

REVOKE ALL ON FUNCTION public.process_paymob_callback(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_paymob_callback(TEXT,TEXT,INTEGER,TEXT,BOOLEAN)
  TO service_role;

COMMIT;
