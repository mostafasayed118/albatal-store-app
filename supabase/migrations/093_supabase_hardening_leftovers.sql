-- Supabase advisor cleanup (2026-12-07): production-only test
-- scaffolding, staging grant drift, and a mutable search path.
--
-- _anon/_as/_paymob_r were created by the adversarial RLS test suite
-- (supabase/tests/test_rls_adversarial.sql) against production and
-- never removed. They are executable by anon/authenticated. IF EXISTS
-- keeps this a no-op on projects where the suite never ran.
DROP FUNCTION IF EXISTS public._anon();
DROP FUNCTION IF EXISTS public._as(text);
DROP TABLE IF EXISTS public._paymob_r;

-- Stock/expiry internals are service-role-only (as already on prod).
-- Staging had drifted to anon/authenticated EXECUTE.
REVOKE ALL ON FUNCTION public.decrement_stock(uuid, text, text, integer)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.increment_stock(uuid, text, text, integer)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.expire_pending_order(uuid)
  FROM PUBLIC, anon, authenticated;

-- Advisor: mutable search path on the shared updated_at trigger helper.
-- The body only calls now(), which lives in pg_catalog.
ALTER FUNCTION public.update_updated_at() SET search_path = pg_catalog;
