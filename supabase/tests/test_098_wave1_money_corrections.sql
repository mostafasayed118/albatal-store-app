-- supabase/tests/test_098_wave1_money_corrections.sql
-- Execution tests for migration 098 (Wave 1 money correctness +
-- corrections). Run against a LOCAL Supabase database only (never
-- staging/production), after every migration through 098 is applied:
--
--   supabase start                       (local stack)
--   psql "$LOCAL_DB_URL" -v ON_ERROR_STOP=1 \
--     -f supabase/tests/test_098_wave1_money_corrections.sql
--
-- Every block creates its own scratch rows (slug/idempotency prefix
-- 't098-'), asserts server-side, prints PASS, and the final block
-- deletes all scratch data. Config mutations happen inside
-- exception-guarded subtransactions so a failed expectation rolls
-- its own mutation back. Auth is emulated with request.jwt.claims
-- (auth.uid()); the two scratch users are created in auth.users +
-- profiles and deleted by the cleanup block.

-- ─── Setup: users, category, products, variants, flash ────────
CREATE TEMP TABLE t098_ids (k TEXT PRIMARY KEY, v UUID);
CREATE TEMP TABLE t098_cfg_backup (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO t098_cfg_backup
SELECT key, value FROM public.app_config
 WHERE key IN ('sample_checkout_enabled', 'metered_checkout_enabled',
               'wholesale_tiers');

DO $$
DECLARE
  v_admin    UUID := gen_random_uuid();
  v_customer UUID := gen_random_uuid();
  v_cat      UUID;
  v_fixed    UUID;
  v_fixed2   UUID;
  v_meter    UUID;
BEGIN
  INSERT INTO t098_ids VALUES ('admin', v_admin), ('customer', v_customer);

  -- Only columns common to every GoTrue schema vintage: some images
  -- name the confirmation timestamp confirmed_at, others
  -- email_confirmed_at; neither is load-bearing for these tests.
  INSERT INTO auth.users (id, instance_id, aud, role, email,
                          encrypted_password, created_at, updated_at)
  VALUES (v_admin, '00000000-0000-0000-0000-000000000000',
          'authenticated', 'authenticated', 't098-admin@test.local',
          '', now(), now()),
         (v_customer, '00000000-0000-0000-0000-000000000000',
          'authenticated', 'authenticated', 't098-customer@test.local',
          '', now(), now());

  -- The on_auth_user_created trigger (001) already made profile rows;
  -- upsert the admin flag instead of inserting blind.
  INSERT INTO public.profiles (id, full_name, is_admin)
  VALUES (v_admin, 'T098 Admin', true),
         (v_customer, 'T098 Customer', false)
  ON CONFLICT (id) DO UPDATE
    SET is_admin = EXCLUDED.is_admin, full_name = EXCLUDED.full_name;

  INSERT INTO public.categories (name, slug) VALUES ('T098', 't098')
  ON CONFLICT (slug) DO NOTHING;
  SELECT id INTO v_cat FROM public.categories WHERE slug = 't098';

  INSERT INTO public.products (id, category_id, name, slug, base_price,
                               is_active, sell_by_length, min_cut_meters)
  VALUES (gen_random_uuid(), v_cat, 'T098 Fixed', 't098-fixed', 10000,
          true, false, NULL)
  RETURNING id INTO v_fixed;
  INSERT INTO t098_ids VALUES ('fixed', v_fixed);

  INSERT INTO public.products (id, category_id, name, slug, base_price,
                               is_active)
  VALUES (gen_random_uuid(), v_cat, 'T098 Fixed2', 't098-fixed2', 10001,
          true)
  RETURNING id INTO v_fixed2;
  INSERT INTO t098_ids VALUES ('fixed2', v_fixed2);

  INSERT INTO public.products (id, category_id, name, slug, base_price,
                               is_active, sell_by_length, min_cut_meters)
  VALUES (gen_random_uuid(), v_cat, 'T098 Meter', 't098-meter', 10000,
          true, true, 1.0)
  RETURNING id INTO v_meter;
  INSERT INTO t098_ids VALUES ('meter', v_meter);

  INSERT INTO public.product_variants (product_id, size, color, stock,
                                       price_override, is_active)
  VALUES (v_fixed, '1m', 'Emerald', 100, NULL, true),
         (v_fixed, '2m', 'Emerald', 100, 8500, true),
         (v_fixed2, '2m', 'Emerald', 100, NULL, true),
         (v_meter, '1m', 'Emerald', 500, NULL, true);

  -- Deterministic flash: fixed sells at 30% (not the also-active 10%);
  -- fixed2 at 15% (truncation fixture 10001 -> 8500); meter at 20%.
  INSERT INTO public.flash_sales (product_id, discount_pct, starts_at,
                                  ends_at, is_active)
  VALUES (v_fixed, 10, now() - interval '1 day', now() + interval '1 day', true),
         (v_fixed, 30, now() - interval '1 day', now() + interval '1 day', true),
         (v_fixed2, 15, now() - interval '1 day', now() + interval '1 day', true),
         (v_meter, 20, now() - interval '1 day', now() + interval '1 day', true);

  RAISE NOTICE 'PASS setup';
END $$;

-- ─── P1: fixed override + deterministic flash (30% of 8500) ────
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_fixed    UUID := (SELECT v FROM t098_ids WHERE k = 'fixed');
  v_unit     INT;
BEGIN
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_customer::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);
  PERFORM public.create_checkout_order(
    p_payment_method := 'cod',
    p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
    p_items := jsonb_build_array(jsonb_build_object(
      'product_id', v_fixed::TEXT, 'size', '2m', 'color', 'Emerald',
      'quantity', 2)),
    p_idempotency_key := 't098-p1');
  SELECT unit_price INTO v_unit FROM public.order_items
   WHERE order_id = (SELECT id FROM public.orders
                      WHERE idempotency_key = 't098-p1');
  ASSERT v_unit = 5950, 'P1 expected trunc(8500*70/100)=5950, got ' || v_unit;
  DELETE FROM public.orders WHERE idempotency_key = 't098-p1';
  RAISE NOTICE 'PASS P1 fixed override + flash';
END $$;

-- ─── P2: truncation fixture 10001 @15% -> 8500 ─────────────────
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_fixed2   UUID := (SELECT v FROM t098_ids WHERE k = 'fixed2');
  v_unit     INT;
BEGIN
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_customer::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);
  PERFORM public.create_checkout_order(
    p_payment_method := 'cod',
    p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
    p_items := jsonb_build_array(jsonb_build_object(
      'product_id', v_fixed2::TEXT, 'size', '2m', 'color', 'Emerald',
      'quantity', 2)),
    p_idempotency_key := 't098-p2');
  SELECT unit_price INTO v_unit FROM public.order_items
   WHERE order_id = (SELECT id FROM public.orders
                      WHERE idempotency_key = 't098-p2');
  ASSERT v_unit = 8500, 'P2 expected trunc(10001*85/100)=8500, got ' || v_unit;
  DELETE FROM public.orders WHERE idempotency_key = 't098-p2';
  RAISE NOTICE 'PASS P2 fixed truncation';
END $$;

-- ─── P3: metered combined formula (flash20 + tier10, 25m x2) ───
-- base 10000: displayed/m = trunc(10000*80*90/10000)=7200;
-- line = half_up(10000*80*90*250*2/100000) = 360000.
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_meter    UUID := (SELECT v FROM t098_ids WHERE k = 'meter');
  v_subtotal INT;
BEGIN
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_customer::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);
  PERFORM public.create_checkout_order(
    p_payment_method := 'cod',
    p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
    p_items := jsonb_build_array(jsonb_build_object(
      'product_id', v_meter::TEXT, 'size', '25', 'color', 'Emerald',
      'quantity', 2, 'meters', 25, 'line_total', 360000,
      'tiered_price', 7200)),
    p_idempotency_key := 't098-p3');
  SELECT subtotal INTO v_subtotal FROM public.orders
   WHERE idempotency_key = 't098-p3';
  ASSERT v_subtotal = 360000,
    'P3 expected subtotal 360000, got ' || v_subtotal;
  DELETE FROM public.orders WHERE idempotency_key = 't098-p3';
  RAISE NOTICE 'PASS P3 metered combined';
END $$;

-- ─── P4: tampered metered line_total is rejected ───────────────
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_meter    UUID := (SELECT v FROM t098_ids WHERE k = 'meter');
  v_raised   BOOLEAN := false;
BEGIN
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_customer::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);
  BEGIN
    PERFORM public.create_checkout_order(
      p_payment_method := 'cod',
      p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
      p_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_meter::TEXT, 'size', '25', 'color', 'Emerald',
        'quantity', 2, 'meters', 25, 'line_total', 360001,
        'tiered_price', 7200)),
      p_idempotency_key := 't098-p4');
  EXCEPTION WHEN OTHERS THEN
    v_raised := true;
  END;
  ASSERT v_raised, 'P4 tampered metered total must be rejected';
  RAISE NOTICE 'PASS P4 metered tamper rejected';
END $$;

-- ─── C1/C2: capability flags fail closed (false/missing/invalid) ─
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_fixed    UUID := (SELECT v FROM t098_ids WHERE k = 'fixed');
  v_meter    UUID := (SELECT v FROM t098_ids WHERE k = 'meter');
  v_state    TEXT;
  v_msg      TEXT;
BEGIN
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_customer::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);

  -- sample flag = false
  BEGIN
    UPDATE public.app_config SET value = 'false'
     WHERE key = 'sample_checkout_enabled';
    PERFORM public.create_checkout_order(
      p_payment_method := 'cod',
      p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
      p_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_fixed::TEXT, 'size', 'sample', 'color', 'Emerald',
        'quantity', 1, 'sample', true)),
      p_idempotency_key := 't098-c1');
    RAISE EXCEPTION 'C1 expected rejection, none raised';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%Sample checkout is not available%',
      'C1 wrong message: ' || v_msg;
  END;

  -- sample flag missing (row deleted inside the guarded block)
  BEGIN
    DELETE FROM public.app_config WHERE key = 'sample_checkout_enabled';
    PERFORM public.create_checkout_order(
      p_payment_method := 'cod',
      p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
      p_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_fixed::TEXT, 'size', 'sample', 'color', 'Emerald',
        'quantity', 1, 'sample', true)),
      p_idempotency_key := 't098-c2');
    RAISE EXCEPTION 'C2 expected rejection, none raised';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%Sample checkout is not available%',
      'C2 wrong message: ' || v_msg;
  END;

  -- metered flag = invalid value
  BEGIN
    UPDATE public.app_config SET value = 'banana'
     WHERE key = 'metered_checkout_enabled';
    PERFORM public.create_checkout_order(
      p_payment_method := 'cod',
      p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
      p_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_meter::TEXT, 'size', '2.5', 'color', 'Emerald',
        'quantity', 1, 'meters', 2.5, 'line_total', 20000)),
      p_idempotency_key := 't098-c3');
    RAISE EXCEPTION 'C3 expected rejection, none raised';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%Metered checkout is not configured%',
      'C3 wrong message: ' || v_msg;
  END;

  -- malformed wholesale tiers ladder
  BEGIN
    UPDATE public.app_config SET value = 'garbage:notanumber'
     WHERE key = 'wholesale_tiers';
    PERFORM public.create_checkout_order(
      p_payment_method := 'cod',
      p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
      p_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_meter::TEXT, 'size', '2.5', 'color', 'Emerald',
        'quantity', 1, 'meters', 2.5, 'line_total', 20000)),
      p_idempotency_key := 't098-c4');
    RAISE EXCEPTION 'C4 expected rejection, none raised';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%Metered checkout is not configured%',
      'C4 wrong message: ' || v_msg;
  END;

  -- plain fixed lines are never blocked by the gated flags
  UPDATE public.app_config SET value = 'false'
   WHERE key IN ('sample_checkout_enabled', 'metered_checkout_enabled');
  PERFORM public.create_checkout_order(
    p_payment_method := 'cod',
    p_address := '{"recipient":"T","line":"1 St","city":"Cairo","phone":"+201001234567"}'::JSONB,
    p_items := jsonb_build_array(jsonb_build_object(
      'product_id', v_fixed::TEXT, 'size', '1m', 'color', 'Emerald',
      'quantity', 1)),
    p_idempotency_key := 't098-c5');
  ASSERT EXISTS (SELECT 1 FROM public.orders
                  WHERE idempotency_key = 't098-c5'),
    'C5 fixed-only cart must succeed with flags off';
  DELETE FROM public.orders WHERE idempotency_key = 't098-c5';

  -- restore seeded values for later blocks
  UPDATE public.app_config c SET value = b.value
    FROM t098_cfg_backup b WHERE c.key = b.key;
  RAISE NOTICE 'PASS C1-C5 capability gates';
END $$;

-- ─── R1: rate-limit prune keeps fresh rows (all window sizes) ──
DO $$
DECLARE
  v_epoch  BIGINT := extract(epoch FROM now())::BIGINT;
  v_old_gone BOOLEAN := false;
  v_i      INT;
BEGIN
  DELETE FROM public.rate_limits WHERE bucket LIKE 'cb:t098-%';
  INSERT INTO public.rate_limits (bucket, window_id, count, created_at)
  VALUES ('cb:t098-long', v_epoch / 3600, 1, now()),
         ('cb:t098-short', v_epoch / 60, 1, now()),
         ('cb:t098-old', v_epoch / 60, 1, now() - interval '49 hours');

  -- prune runs with p=0.01 per take(); loop until it fires.
  FOR v_i IN 1..3000 LOOP
    PERFORM public.rate_limit_take('cb:t098-proof', 1000, 60);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.rate_limits
                           WHERE bucket = 'cb:t098-old');
  END LOOP;

  ASSERT NOT EXISTS (SELECT 1 FROM public.rate_limits
                      WHERE bucket = 'cb:t098-old'),
    'R1 row older than 48h must be pruned';
  ASSERT EXISTS (SELECT 1 FROM public.rate_limits
                  WHERE bucket = 'cb:t098-long'),
    'R1 fresh long-window row must survive';
  ASSERT EXISTS (SELECT 1 FROM public.rate_limits
                  WHERE bucket = 'cb:t098-short'),
    'R1 fresh short-window row must survive';
  DELETE FROM public.rate_limits WHERE bucket LIKE 'cb:t098-%';
  RAISE NOTICE 'PASS R1 rate-limit retention boundary';
END $$;

-- ─── Q1-Q6: refund queue lifecycle ─────────────────────────────
DO $$
DECLARE
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
  v_admin    UUID := (SELECT v FROM t098_ids WHERE k = 'admin');
  v_fixed    UUID := (SELECT v FROM t098_ids WHERE k = 'fixed');
  v_variant  UUID;
  v_stock0   INT;
  v_order1   UUID; v_pay1 UUID;
  v_order2   UUID; v_pay2 UUID;
  v_order3   UUID; v_pay3 UUID;
  v_order4   UUID; v_pay4 UUID;
  v_order5   UUID; v_pay5 UUID;
  v_result   JSONB;
  v_queue_id UUID;
  v_stock1   INT;
BEGIN
  -- known stock baseline on the fixed 1m variant
  SELECT id, stock INTO v_variant, v_stock0
    FROM public.product_variants
   WHERE product_id = v_fixed AND size = '1m' AND color = 'Emerald';
  UPDATE public.product_variants SET stock = 10 WHERE id = v_variant;

  -- scratch expired orders + pending payments + unrestored items
  FOR v_i IN 1..5 LOOP
    DECLARE
      v_oid UUID := gen_random_uuid();
      v_pid UUID := gen_random_uuid();
    BEGIN
      INSERT INTO public.orders (id, user_id, status, subtotal, shipping,
                                 total, payment_method, address_snapshot,
                                 expires_at)
      VALUES (v_oid, v_customer, 'pending', 25900, 0, 25900, 'paymob_card',
              '{}'::JSONB, now() - interval '1 hour');
      INSERT INTO public.payments (id, order_id, user_id, method, amount,
                                   status, paymob_order_id)
      VALUES (v_pid, v_oid, v_customer, 'paymob_card', 25900, 'pending',
              'po-t098-q' || v_i);
      INSERT INTO public.order_items (order_id, product_id, variant_id,
                                      product_name, size, color,
                                      unit_price, quantity, restored)
      VALUES (v_oid, v_fixed, v_variant, 'T098 Fixed', '1m', 'Emerald',
              8633, 3, false);
      IF v_i = 1 THEN v_order1 := v_oid; v_pay1 := v_pid; END IF;
      IF v_i = 2 THEN v_order2 := v_oid; v_pay2 := v_pid; END IF;
      IF v_i = 3 THEN v_order3 := v_oid; v_pay3 := v_pid; END IF;
      IF v_i = 4 THEN v_order4 := v_oid; v_pay4 := v_pid; END IF;
      IF v_i = 5 THEN v_order5 := v_oid; v_pay5 := v_pid; END IF;
    END;
  END LOOP;
  INSERT INTO t098_ids VALUES
    ('q1', v_order1), ('q2', v_order2), ('q3', v_order3),
    ('q4', v_order4), ('q5', v_order5), ('q_variant', v_variant);

  -- Q1 first insert: queues, cancels, flags, restores stock, audits
  v_result := public.process_paymob_callback(
    'po-t098-q1', 'txn-t098-1', 25900, 'EGP', true);
  ASSERT (v_result ->> 'code') = 'refund_queued',
    'Q1 expected refund_queued: ' || v_result::TEXT;
  ASSERT EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                  WHERE paymob_txn_id = 'txn-t098-1'
                    AND payment_id = v_pay1 AND order_id = v_order1
                    AND reason = 'paid_after_expiry'
                    AND status = 'pending'),
    'Q1 queue row must carry payment_id + reason';
  ASSERT (SELECT status::TEXT FROM public.orders WHERE id = v_order1)
         = 'cancelled', 'Q1 order must be cancelled';
  ASSERT (SELECT refund_needed FROM public.orders WHERE id = v_order1),
    'Q1 order must be refund_needed';
  SELECT stock INTO v_stock1 FROM public.product_variants WHERE id = v_variant;
  ASSERT v_stock1 = 13,
    'Q1 stock must be restored once (+3): got ' || v_stock1;
  ASSERT (SELECT status FROM public.payments WHERE id = v_pay1) = 'pending',
    'Q1 payment must NOT be marked paid';
  ASSERT EXISTS (SELECT 1 FROM public.state_transitions
                  WHERE entity_type = 'order' AND entity_id = v_order1
                    AND old_status = 'pending' AND new_status = 'cancelled'
                    AND caller = 'paymob-callback'),
    'Q1 audit transition missing';
  RAISE NOTICE 'PASS Q1 queue + cancel + stock + audit';

  -- Q2 duplicate, same txn + same order: already queued, no changes
  v_result := public.process_paymob_callback(
    'po-t098-q1', 'txn-t098-1', 25900, 'EGP', true);
  ASSERT (v_result ->> 'code') = 'refund_already_queued'
     AND (v_result ->> 'ok') = 'true',
    'Q2 expected refund_already_queued ok: ' || v_result::TEXT;
  ASSERT (SELECT count(*) FROM public.paymob_refund_reviews
           WHERE paymob_txn_id = 'txn-t098-1') = 1,
    'Q2 must not insert a second row';
  SELECT stock INTO v_stock1 FROM public.product_variants WHERE id = v_variant;
  ASSERT v_stock1 = 13, 'Q2 stock must not restore twice: got ' || v_stock1;
  RAISE NOTICE 'PASS Q2 duplicate same order';

  -- Q3 same txn, DIFFERENT order: distinct conflict, nothing flagged
  v_result := public.process_paymob_callback(
    'po-t098-q2', 'txn-t098-1', 25900, 'EGP', true);
  ASSERT (v_result ->> 'code') = 'refund_txn_conflict',
    'Q3 expected refund_txn_conflict: ' || v_result::TEXT;
  ASSERT (SELECT status::TEXT FROM public.orders WHERE id = v_order2)
         = 'pending', 'Q3 second order must stay pending';
  ASSERT NOT (SELECT COALESCE(refund_needed, false)
                FROM public.orders WHERE id = v_order2),
    'Q3 second order must NOT be refund_needed';
  ASSERT NOT EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                      WHERE order_id = v_order2),
    'Q3 must not queue a row for the second order';
  ASSERT EXISTS (SELECT 1 FROM public.state_transitions
                  WHERE entity_type = 'payment' AND entity_id = v_pay2
                    AND new_status = 'refund_txn_conflict'),
    'Q3 conflict audit row missing';
  RAISE NOTICE 'PASS Q3 duplicate different order conflict';

  -- Q4 expired + failure: terminal ack, no queue row
  v_result := public.process_paymob_callback(
    'po-t098-q3', 'txn-t098-4', 25900, 'EGP', false);
  ASSERT (v_result ->> 'code') = 'expired_payment_failed'
     AND (v_result ->> 'ok') = 'true',
    'Q4 expected expired_payment_failed: ' || v_result::TEXT;
  ASSERT NOT EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                      WHERE paymob_txn_id = 'txn-t098-4'),
    'Q4 must queue nothing';
  RAISE NOTICE 'PASS Q4 expired failure';

  -- Q5 amount mismatch queues with its reason
  v_result := public.process_paymob_callback(
    'po-t098-q4', 'txn-t098-5', 25901, 'EGP', true);
  ASSERT (v_result ->> 'code') = 'refund_queued'
     AND EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                  WHERE paymob_txn_id = 'txn-t098-5'
                    AND reason = 'amount_mismatch'),
    'Q5 expected amount_mismatch queue: ' || v_result::TEXT;

  -- Q6 currency mismatch queues with its reason
  v_result := public.process_paymob_callback(
    'po-t098-q5', 'txn-t098-6', 25900, 'USD', true);
  ASSERT (v_result ->> 'code') = 'refund_queued'
     AND EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                  WHERE paymob_txn_id = 'txn-t098-6'
                    AND reason = 'currency_mismatch'),
    'Q6 expected currency_mismatch queue: ' || v_result::TEXT;
  RAISE NOTICE 'PASS Q5/Q6 mismatch reasons';

  -- Q7 admin list works; non-admin claims are denied (42501)
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_admin::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_admin::TEXT, true);
  ASSERT (SELECT count(*) FROM public.list_paymob_refund_reviews('pending')
           WHERE paymob_txn_id LIKE 'txn-t098-%') >= 3,
    'Q7 admin must list pending rows';
  BEGIN
    PERFORM set_config('request.jwt.claims',
               json_build_object('sub', v_customer::TEXT,
                                 'role', 'authenticated')::TEXT, true);
    PERFORM set_config('request.jwt.claim.sub', v_customer::TEXT, true);
    PERFORM * FROM public.list_paymob_refund_reviews('pending');
    RAISE EXCEPTION 'Q7 non-admin must be denied';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    NULL; -- assert_admin denial, as required
  END;
  RAISE NOTICE 'PASS Q7 admin list + non-admin denial';

  -- Q8 table privileges: anon/authenticated have NO direct access
  ASSERT NOT has_table_privilege('anon', 'public.paymob_refund_reviews', 'SELECT'),
    'Q8 anon must have no SELECT on the queue';
  ASSERT NOT has_table_privilege('authenticated',
                                 'public.paymob_refund_reviews', 'SELECT'),
    'Q8 authenticated must have no SELECT on the queue';
  ASSERT NOT has_function_privilege('anon',
    'public.list_paymob_refund_reviews(TEXT)', 'EXECUTE'),
    'Q8 anon must have no EXECUTE on the list RPC';
  RAISE NOTICE 'PASS Q8 RLS/privilege denial basis';

  -- Q9 closure: reject needs a note; approve records the refund and
  -- closes the row; direct mark-refunded closes its queue row too.
  SELECT id INTO v_queue_id FROM public.paymob_refund_reviews
   WHERE paymob_txn_id = 'txn-t098-5';
  PERFORM set_config('request.jwt.claims',
             json_build_object('sub', v_admin::TEXT,
                               'role', 'authenticated')::TEXT, true);
  PERFORM set_config('request.jwt.claim.sub', v_admin::TEXT, true);
  BEGIN
    PERFORM public.review_paymob_refund_review(v_queue_id, 'rejected', NULL);
    RAISE EXCEPTION 'Q9 reject without note must fail';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    NULL; -- reject_note_required
  END;
  ASSERT (SELECT status FROM public.paymob_refund_reviews WHERE id = v_queue_id)
         = 'pending', 'Q9 row stays pending after note-less reject';

  PERFORM public.review_paymob_refund_review(
    v_queue_id, 'rejected', 'customer already repaid directly');
  ASSERT (SELECT status FROM public.paymob_refund_reviews WHERE id = v_queue_id)
         = 'rejected', 'Q9 row must be rejected';
  ASSERT (SELECT refund_needed FROM public.orders WHERE id = v_order4),
    'Q9 rejection must NOT clear refund_needed';

  SELECT id INTO v_queue_id FROM public.paymob_refund_reviews
   WHERE paymob_txn_id = 'txn-t098-1';
  PERFORM public.review_paymob_refund_review(
    v_queue_id, 'approved', 'manual refund sent');
  ASSERT (SELECT status FROM public.paymob_refund_reviews WHERE id = v_queue_id)
         = 'approved', 'Q9 approval must close the queue row';
  ASSERT (SELECT status::TEXT FROM public.orders WHERE id = v_order1)
         = 'refunded', 'Q9 approval must record the order refunded';

  PERFORM public.admin_mark_order_refunded(v_order5, 'manual refund sent');
  ASSERT (SELECT status::TEXT FROM public.orders WHERE id = v_order5)
         = 'refunded', 'Q9 direct mark must refund the order';
  ASSERT EXISTS (SELECT 1 FROM public.paymob_refund_reviews
                  WHERE order_id = v_order5 AND status = 'approved'),
    'Q9 direct mark must close the queue row';
  RAISE NOTICE 'PASS Q9 refund closure linkage';
END $$;

-- ─── Cleanup ───────────────────────────────────────────────────
DO $$
DECLARE
  v_admin    UUID := (SELECT v FROM t098_ids WHERE k = 'admin');
  v_customer UUID := (SELECT v FROM t098_ids WHERE k = 'customer');
BEGIN
  DELETE FROM public.paymob_refund_reviews
   WHERE paymob_txn_id LIKE 'txn-t098-%';
  DELETE FROM public.payments WHERE paymob_order_id LIKE 'po-t098-%';
  DELETE FROM public.orders WHERE user_id IN (v_admin, v_customer);
  DELETE FROM public.state_transitions
   WHERE entity_id IN (SELECT v FROM t098_ids);
  DELETE FROM public.flash_sales
   WHERE product_id IN (SELECT id FROM public.products
                         WHERE slug LIKE 't098-%');
  DELETE FROM public.products WHERE slug LIKE 't098-%';
  DELETE FROM public.categories WHERE slug = 't098';
  DELETE FROM public.profiles WHERE id IN (v_admin, v_customer);
  DELETE FROM auth.users WHERE id IN (v_admin, v_customer);
  -- config was restored in-block; assert the backup matches reality
  ASSERT NOT EXISTS (
    SELECT 1 FROM t098_cfg_backup b
    LEFT JOIN public.app_config c ON c.key = b.key
    WHERE c.value IS DISTINCT FROM b.value),
    'cleanup: app_config differs from pre-test backup';
  RAISE NOTICE 'PASS cleanup';
END $$;

DROP TABLE t098_ids;
DROP TABLE t098_cfg_backup;
SELECT 'ALL 098 CHECKS PASSED' AS result;
