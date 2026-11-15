-- ═══════════════════════════════════════════════════════════
-- Proof: migration 084 — cancel_order + tracking columns/RPC
-- Run AFTER applying 084, as the table owner (postgres).
-- Static/read-only. Every check RAISEs 'FAIL 084 …' on violation;
-- silence = pass. NOT EXECUTED against any database in this session.
-- ═══════════════════════════════════════════════════════════

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'orders'
       AND column_name = 'carrier'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'orders'
       AND column_name = 'tracking_number'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'orders'
       AND column_name = 'refund_needed'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'orders'
       AND column_name = 'cancelled_at'
  ) THEN
    RAISE EXCEPTION 'FAIL 084: one or more order columns missing';
  END IF;
END $$;

DO $$
BEGIN
  IF to_regprocedure('public.cancel_order(uuid)') IS NULL THEN
    RAISE EXCEPTION 'FAIL 084: cancel_order missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = to_regprocedure('public.cancel_order(uuid)')
       AND p.prosecdef
       AND p.proconfig IS NOT NULL
       AND 'search_path=public, pg_temp' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'FAIL 084: cancel_order must be SECURITY DEFINER with pinned search_path';
  END IF;
END $$;

DO $$
BEGIN
  IF to_regprocedure('public.admin_set_order_tracking(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'FAIL 084: admin_set_order_tracking missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = to_regprocedure('public.admin_set_order_tracking(uuid,text,text)')
       AND p.prosecdef
       AND p.proconfig IS NOT NULL
       AND 'search_path=public, pg_temp' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'FAIL 084: admin_set_order_tracking must be SECURITY DEFINER with pinned search_path';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'trg_dispatch_order_notification_tracking'
       AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'FAIL 084: tracking notification trigger missing';
  END IF;
END $$;

DO $$
BEGIN
  IF has_function_privilege('anon', 'public.cancel_order(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 084: anon must not execute cancel_order';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.cancel_order(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 084: authenticated must execute cancel_order';
  END IF;
END $$;

-- Manual scenarios (commented; need two seeded users + orders):
-- 1. owner pending -> cancel_order -> ok=true, status cancelled, stock restored once.
-- 2. owner paid -> ok=true, refund_needed=true.
-- 3. owner processing/shipped -> ok=false, code not_cancellable.
-- 4. other user -> ok=false, code order_not_found.
-- 5. double tap -> second returns already_cancelled; stock unchanged.
-- 6. admin_set_order_tracking('order', 'Aramex', 'AWB123') updates both
--    columns and mirrors payment_id for the 080 email payload.
