-- ============================================================
-- Migration 091: admin replies to product reviews
-- ============================================================
-- product_reviews (001/057) carries the moderation status but no way
-- for the shop to answer a review. Three additive columns hold one
-- reply per review; the public view appends it after author_name so the
-- storefront reads it with the review it belongs to.
--
--   admin_reply   TEXT NULL      trimmed; NULL/blank means "no reply"
--   replied_at    TIMESTAMPTZ    set when a reply is written, cleared
--                                when the reply is removed
--   replied_by    UUID           the admin who last wrote it
--
-- Writes go through admin_reply_to_review(), SECURITY DEFINER behind
-- assert_admin(); the table's existing admin-write RLS is unchanged.
--
-- The public view is REPLACED (not dropped) so its OID and grants stay
-- put; the two new columns are appended at the end, which is the only
-- shape CREATE OR REPLACE VIEW accepts.
--
-- Idempotent: ADD COLUMN IF NOT EXISTS + CREATE OR REPLACE.
-- Owner review required before apply (AGENTS.md migration gate).
-- ============================================================

BEGIN;

ALTER TABLE public.product_reviews
  ADD COLUMN IF NOT EXISTS admin_reply TEXT,
  ADD COLUMN IF NOT EXISTS replied_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS replied_by UUID
    REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE OR REPLACE FUNCTION public.admin_reply_to_review(
  p_review_id UUID,
  p_reply TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reply TEXT := NULLIF(btrim(COALESCE(p_reply, '')), '');
BEGIN
  PERFORM public.assert_admin();

  IF p_review_id IS NULL THEN
    RAISE EXCEPTION 'invalid_review_id' USING ERRCODE = '22023';
  END IF;
  IF v_reply IS NOT NULL AND char_length(v_reply) > 1000 THEN
    RAISE EXCEPTION 'reply_too_long' USING ERRCODE = '22023';
  END IF;

  UPDATE public.product_reviews
     SET admin_reply = v_reply,
         replied_at = CASE WHEN v_reply IS NULL THEN NULL ELSE now() END,
         replied_by = CASE WHEN v_reply IS NULL THEN NULL ELSE auth.uid() END
   WHERE id = p_review_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'review_not_found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_reply_to_review(UUID, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reply_to_review(UUID, TEXT)
  TO authenticated;

CREATE OR REPLACE VIEW public.product_reviews_public AS
SELECT r.id,
       r.product_id,
       r.rating,
       r.text,
       r.photo_url,
       r.created_at,
       COALESCE(NULLIF(p.full_name, ''::text), 'Al Batal'::text) AS author_name,
       r.admin_reply,
       r.replied_at
  FROM public.product_reviews r
  LEFT JOIN public.profiles p ON p.id = r.user_id
 WHERE r.status = 'approved'::text;

GRANT SELECT ON public.product_reviews_public TO anon, authenticated;

COMMIT;
