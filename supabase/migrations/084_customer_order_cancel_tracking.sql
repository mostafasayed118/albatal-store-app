-- ═══════════════════════════════════════════════════════════
-- 084_customer_order_cancel_tracking.sql
-- Customer cancellation + carrier/tracking number.
--
-- STATUS MODEL (existing, unchanged):
--   pending  -> cancelled                    (admin only today)
--   placed   -> processing | cancelled       (admin)
--   paid     -> processing | cancelled       (admin)
--   processing -> shipped | cancelled        (admin)
--   shipped  -> delivered | cancelled        (admin)
--   delivered/cancelled/refunded -> terminal (admin)
--   pending  -> paid                         (payment callback only)
--
-- CUSTOMER CANCELLATION (new):
--   * only the order owner,
--   * only pending / placed / paid (never processing, shipped, delivered),
--   * conditional UPDATE after FOR UPDATE, so a double tap or a racing
--     admin transition cannot cancel twice,
--   * paid cancellations set refund_needed = true; NO refund provider
--     call is invented here (owner action remains).
--   * stock is restored exactly once through the existing
--     stock_restorations ledger + order_items.restored trigger (014/079).
--   * the 080 status trigger sends order_cancelled email/push.
--
-- TRACKING (new):
--   * carrier / tracking_number are nullable, length-capped columns.
--   * admin_set_order_tracking is the only write path; it mirrors the
--     value into legacy payment_id so the existing 080 notification
--     payload keeps carrying the tracking string without an Edge
--     Function change.
--   * a tracking-change trigger fires the same order_shipped event when
--     the order is already shipped and the tracking is set later.
-- ═══════════════════════════════════════════════════════════

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS carrier text,
  ADD COLUMN IF NOT EXISTS tracking_number text,
  ADD COLUMN IF NOT EXISTS refund_needed boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'orders_carrier_len'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_carrier_len
      CHECK (carrier IS NULL OR char_length(carrier) <= 80);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'orders_tracking_len'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_tracking_len
      CHECK (tracking_number IS NULL OR char_length(tracking_number) <= 80);
  END IF;
END
$$;

CREATE OR REPLACE FUNCTION public.cancel_order(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order     public.orders%ROWTYPE;
  v_user      uuid := auth.uid();
  v_restored  uuid;
BEGIN
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'not_authenticated');
  END IF;

  SELECT * INTO v_order
    FROM public.orders
   WHERE id = p_order_id
   FOR UPDATE;

  -- Same response for missing and foreign orders: no enumeration.
  IF NOT FOUND OR v_order.user_id <> v_user THEN
    RETURN jsonb_build_object('ok', false, 'code', 'order_not_found');
  END IF;

  IF v_order.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'already_cancelled');
  END IF;

  -- Default policy (OWNER DECISION): pending + placed + paid are
  -- cancellable; processing/shipped are already in fulfillment.
  IF v_order.status NOT IN ('pending', 'placed', 'paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'not_cancellable');
  END IF;

  -- Conditional update makes the transition race-safe even after the
  -- row lock (a concurrent admin transition sees the new status).
  UPDATE public.orders
     SET status = 'cancelled'::order_status,
         cancelled_at = now(),
         refund_needed = (v_order.status = 'paid'),
         updated_at = now()
   WHERE id = p_order_id
     AND user_id = v_user
     AND status = v_order.status;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'cancel_race');
  END IF;

  -- Restore reserved stock exactly once, reusing the existing ledger and
  -- the restored=false -> true trigger from migration 014.
  INSERT INTO public.stock_restorations (order_id, restored_at)
    VALUES (p_order_id, now())
    ON CONFLICT (order_id) DO NOTHING
    RETURNING order_id INTO v_restored;

  IF v_restored IS NOT NULL THEN
    UPDATE public.order_items
       SET restored = true
     WHERE order_id = p_order_id
       AND restored = false;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'cancelled',
    'refund_needed', (v_order.status = 'paid')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_order(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.cancel_order(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.cancel_order(uuid) TO authenticated;

COMMENT ON FUNCTION public.cancel_order(uuid) IS
  'Customer cancellation (084): ownership + status checks, race-safe '
  'conditional update, stock restored once through the 014/079 ledger, '
  'refund_needed for paid orders, and the 080 notification trigger.';

CREATE OR REPLACE FUNCTION public.admin_set_order_tracking(
  p_order_id uuid,
  p_carrier text,
  p_tracking_number text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_is_admin boolean;
BEGIN
  SELECT coalesce(p.is_admin, false)
    INTO v_is_admin
    FROM public.profiles p
   WHERE p.id = auth.uid();

  IF NOT v_is_admin THEN
    RAISE EXCEPTION 'Admin access required';
  END IF;

  IF p_carrier IS NOT NULL AND char_length(btrim(p_carrier)) > 80 THEN
    RAISE EXCEPTION 'Carrier name is too long';
  END IF;
  IF p_tracking_number IS NOT NULL
     AND char_length(btrim(p_tracking_number)) > 80 THEN
    RAISE EXCEPTION 'Tracking number is too long';
  END IF;

  UPDATE public.orders
     SET carrier = coalesce(nullif(btrim(p_carrier), ''), carrier),
         tracking_number = coalesce(
           nullif(btrim(p_tracking_number), ''), tracking_number
         ),
         -- Legacy notification payload reads payment_id as `tracking`.
         payment_id = coalesce(
           nullif(btrim(p_tracking_number), ''), payment_id
         ),
         updated_at = now()
   WHERE id = p_order_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_order_tracking(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_order_tracking(uuid, text, text)
  TO authenticated;

COMMENT ON FUNCTION public.admin_set_order_tracking(uuid, text, text) IS
  'Admin-only tracking write (084): length-capped carrier/tracking, '
  'legacy payment_id mirror for the 080 notification payload.';

-- If tracking is set after the order is already shipped, the status
-- trigger has already fired; this second trigger sends the same
-- order_shipped email/push with the now-present tracking value.
DROP TRIGGER IF EXISTS trg_dispatch_order_notification_tracking
  ON public.orders;
CREATE TRIGGER trg_dispatch_order_notification_tracking
  AFTER UPDATE OF tracking_number ON public.orders
  FOR EACH ROW
  WHEN (
    OLD.tracking_number IS DISTINCT FROM NEW.tracking_number
    AND NEW.status = 'shipped'
  )
  EXECUTE FUNCTION public.dispatch_order_notification();
