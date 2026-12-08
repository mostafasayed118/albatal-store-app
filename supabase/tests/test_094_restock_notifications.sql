-- supabase/tests/test_094_restock_notifications.sql  (proof)
-- Run via: psql $STAGING_DB_URL -f supabase/tests/test_094_restock_notifications.sql
-- Run AFTER applying 094. Static checks are read-only; the behavioral
-- block at the bottom is commented out because it mutates product stock.

-- ─── 1. Tables + RLS ─────────────────────────────────────────────────
SELECT 'restock_subscriptions table' AS check,
  (SELECT count(*) FROM pg_tables
    WHERE schemaname='public' AND tablename='restock_subscriptions') AS value;
-- expect 1

SELECT 'restock_notifications table' AS check,
  (SELECT count(*) FROM pg_tables
    WHERE schemaname='public' AND tablename='restock_notifications') AS value;
-- expect 1

SELECT 'subscriptions rls' AS check,
  (SELECT relrowsecurity FROM pg_class
    WHERE oid='public.restock_subscriptions'::regclass) AS value;
-- expect true

SELECT 'notifications rls' AS check,
  (SELECT relrowsecurity FROM pg_class
    WHERE oid='public.restock_notifications'::regclass) AS value;
-- expect true

SELECT 'subscriptions policies' AS check,
  (SELECT string_agg(policyname, ',' ORDER BY policyname) FROM pg_policies
    WHERE schemaname='public' AND tablename='restock_subscriptions') AS value;
-- expect restock_subscriptions_delete_own,restock_subscriptions_insert_own,restock_subscriptions_select_own

SELECT 'notifications policies' AS check,
  (SELECT count(*) FROM pg_policies
    WHERE schemaname='public' AND tablename='restock_notifications') AS value;
-- expect 0 (service role only)

SELECT 'notifications client grants' AS check,
  (SELECT count(*) FROM information_schema.role_table_grants
    WHERE table_name='restock_notifications'
      AND grantee IN ('anon','authenticated')) AS value;
-- expect 0

SELECT 'subscriptions authenticated grants' AS check,
  (SELECT string_agg(privilege_type, ',' ORDER BY privilege_type)
     FROM information_schema.role_table_grants
    WHERE table_name='restock_subscriptions' AND grantee='authenticated') AS value;
-- expect DELETE,INSERT,SELECT

-- ─── 2. Trigger function: definer + pinned search_path ───────────────
SELECT 'notify fn secdef' AS check,
  (SELECT prosecdef FROM pg_proc
    WHERE oid='public.notify_restock_subscribers()'::regprocedure) AS value;
-- expect true

SELECT 'notify fn search_path pinned' AS check,
  COALESCE((SELECT bool_or(c ~ '^search_path=(""|)$') FROM pg_proc p,
      unnest(p.proconfig) c
    WHERE p.oid='public.notify_restock_subscribers()'::regprocedure), false) AS value;
-- expect true

SELECT 'notify fn client grants' AS check,
  (SELECT count(*) FROM information_schema.routine_privileges
    WHERE routine_name='notify_restock_subscribers'
      AND grantee IN ('anon','authenticated','PUBLIC')) AS value;
-- expect 0 (trigger functions are invoked by the system, not EXECUTE)

SELECT 'stock trigger' AS check,
  (SELECT count(*) FROM pg_trigger
    WHERE tgrelid='public.product_variants'::regclass
      AND tgname='trg_notify_restock_subscribers'
      AND NOT tgisinternal) AS value;
-- expect 1

-- ─── 3. Behavioral proof (mutates stock; run on staging only) ────────
-- As a customer with a real subscription row:
--   INSERT INTO public.restock_subscriptions (user_id, product_id)
--   VALUES ('<user uuid>', '<product uuid>');
--   UPDATE public.product_variants SET stock = stock + 1
--    WHERE product_id = '<product uuid>' AND stock = 0;
--   SELECT count(*) FROM public.restock_notifications
--    WHERE product_id = '<product uuid>' AND sent_at IS NULL;
--   -- expect 1 (one outbox row)
--   SELECT count(*) FROM public.restock_subscriptions
--    WHERE product_id = '<product uuid>';
--   -- expect 0 (subscription consumed)
-- As anon: SELECT from restock_subscriptions returns 0 rows (RLS);
--   INSERT is rejected by the WITH CHECK policy.
