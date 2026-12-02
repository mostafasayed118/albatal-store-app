-- ============================================================
-- Migration 089: admin refund recording
-- ============================================================
-- Verified gap: order_status has had 'refunded' since 001, but
-- update_order_status (014) treats delivered/cancelled/refunded as
-- terminal, so nothing in the app can ever reach it. orders.refund_needed
-- is set by customer cancellation of a paid order and is display-only.
--
-- Owner-approved transition table (2026-12-02):
--   allowed from: paid, processing, shipped, delivered
--   allowed from: cancelled ONLY when refund_needed = true
--   already refunded -> idempotent success
--   anything else    -> 22023 'cannot be refunded from status …'
--
-- This is an ACCOUNTING action: it records the refund and flips the
-- successful payment row to 'refunded'. It deliberately makes no provider
-- call and moves no money; the owner performs the transfer manually.
--
-- Audit: the existing audit_order_status_change trigger on orders records
-- the transition in state_transitions; refund_note carries the admin note.
--
-- Idempotent: additive column + CREATE OR REPLACE.
-- Owner review required before apply (AGENTS.md migration gate).
-- ============================================================

BEGIN;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS refund_note TEXT;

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

COMMIT;
