-- ============================================================
-- Migration 094: server-side back-in-stock notifications
-- ============================================================
-- The wishlist/details "Notify me when back in stock" toggle used to
-- live only on the device (SharedPreferences). This migration adds the
-- server half:
--
--   restock_subscriptions  one row per (customer, product) opt-in.
--                          Owner-only RLS: a customer can read, insert
--                          and delete only their own rows.
--   restock_notifications  outbox rows written by the stock trigger.
--                          RLS is enabled with NO policies: only the
--                          service role (Edge Function) can touch it.
--
-- When a product's total variant stock crosses from 0 to > 0, the
-- SECURITY DEFINER trigger below enqueues one outbox row per waiting
-- subscription and deletes those subscriptions (one notification per
-- restock). The function is fail-soft: an outbox failure is a WARNING,
-- never a failed stock update.
--
-- Delivery: supabase/functions/push-restock reads unsent outbox rows
-- and sends OneSignal pushes (external user id = auth user id). It is
-- internal-key protected and verify_jwt=false; an operator schedules
-- it (pg_cron / external scheduler) after deploying.
--
-- Idempotent: CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE,
-- DROP POLICY/TRIGGER IF EXISTS. Owner review required before apply.
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.restock_subscriptions (
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, product_id)
);

CREATE TABLE IF NOT EXISTS public.restock_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at TIMESTAMPTZ
);

-- The Edge Function only ever scans unsent rows oldest-first.
CREATE INDEX IF NOT EXISTS restock_notifications_unsent_idx
  ON public.restock_notifications (created_at)
  WHERE sent_at IS NULL;

CREATE INDEX IF NOT EXISTS restock_subscriptions_product_idx
  ON public.restock_subscriptions (product_id);

ALTER TABLE public.restock_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.restock_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "restock_subscriptions_select_own"
  ON public.restock_subscriptions;
CREATE POLICY "restock_subscriptions_select_own"
  ON public.restock_subscriptions FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "restock_subscriptions_insert_own"
  ON public.restock_subscriptions;
CREATE POLICY "restock_subscriptions_insert_own"
  ON public.restock_subscriptions FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "restock_subscriptions_delete_own"
  ON public.restock_subscriptions;
CREATE POLICY "restock_subscriptions_delete_own"
  ON public.restock_subscriptions FOR DELETE
  USING (auth.uid() = user_id);

-- No policies on purpose on the outbox: service role only.
REVOKE ALL ON TABLE public.restock_notifications FROM anon, authenticated;

REVOKE ALL ON TABLE public.restock_subscriptions FROM anon;
GRANT SELECT, INSERT, DELETE ON TABLE public.restock_subscriptions
  TO authenticated;

CREATE OR REPLACE FUNCTION public.notify_restock_subscribers()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_total integer;
  v_delta integer;
BEGIN
  -- Recursion guard: this function never touches product_variants, but
  -- a transaction-local flag keeps any future edit from re-entering the
  -- notification path. It only suppresses our own re-entry, so a stock
  -- restore performed inside another trigger still notifies.
  IF pg_catalog.current_setting('app.restock_notify', true) = 'on' THEN
    RETURN NEW;
  END IF;

  v_delta := NEW.stock - OLD.stock;
  IF v_delta <= 0 THEN
    RETURN NEW;
  END IF;

  -- Total stock AFTER this row update, and the pre-update total derived
  -- from the delta: notify only when the product crossed 0 -> > 0.
  SELECT COALESCE(sum(pv.stock), 0)
    INTO v_total
    FROM public.product_variants pv
   WHERE pv.product_id = NEW.product_id;

  IF v_total <= 0 OR v_total - v_delta <> 0 THEN
    RETURN NEW;
  END IF;

  PERFORM pg_catalog.set_config('app.restock_notify', 'on', true);

  BEGIN
    INSERT INTO public.restock_notifications (user_id, product_id)
    SELECT s.user_id, s.product_id
      FROM public.restock_subscriptions s
     WHERE s.product_id = NEW.product_id;

    DELETE FROM public.restock_subscriptions s
     WHERE s.product_id = NEW.product_id;
  EXCEPTION WHEN OTHERS THEN
    -- A notification failure must never block a stock update.
    RAISE WARNING 'restock notification enqueue failed: %', SQLERRM;
  END;

  PERFORM pg_catalog.set_config('app.restock_notify', 'off', true);

  RETURN NEW;
END;
$fn$;

COMMENT ON FUNCTION public.notify_restock_subscribers() IS
  'Stock trigger (094): enqueues one restock outbox row per waiting '
  'subscription when a product crosses 0 -> in stock, then clears those '
  'subscriptions. Fail-soft; never blocks the stock update.';

REVOKE ALL ON FUNCTION public.notify_restock_subscribers() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.notify_restock_subscribers() FROM anon;
REVOKE ALL ON FUNCTION public.notify_restock_subscribers() FROM authenticated;

DROP TRIGGER IF EXISTS trg_notify_restock_subscribers
  ON public.product_variants;
CREATE TRIGGER trg_notify_restock_subscribers
  AFTER UPDATE OF stock ON public.product_variants
  FOR EACH ROW
  WHEN (OLD.stock IS DISTINCT FROM NEW.stock AND NEW.stock > OLD.stock)
  EXECUTE FUNCTION public.notify_restock_subscribers();

COMMIT;
