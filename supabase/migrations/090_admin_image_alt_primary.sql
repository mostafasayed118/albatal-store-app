-- ============================================================
-- Migration 090: admin image alt text + primary image
-- ============================================================
-- product_images has carried alt_text, sort_order and is_primary since
-- 001 (001:66), and the storefront renders the first row by sort_order.
-- Two gaps remain:
--
--   1. Nothing can write alt_text. Worse, admin_set_product_images (073)
--      replaces every row for the product, so any alt text written by
--      another path would be erased on the next upload or reorder.
--   2. is_primary is derived at insert time, but there is no way to
--      promote an image that is not already first.
--
-- admin_set_product_images is recreated here ONLY to carry alt_text
-- across its delete/insert cycle. Its validation, ordering and
-- is_primary derivation are byte-for-byte the 073 behaviour.
--
-- Two new RPCs, both fail closed behind assert_admin():
--   admin_set_image_alt(p_product_id, p_storage_path, p_alt)
--     * trims, treats NULL/blank as "clear", caps at 200 characters.
--   admin_set_primary_image(p_product_id, p_storage_path)
--     * the chosen row takes sort_order 0 and is_primary; the rest keep
--       their relative order behind it, so nothing else moves.
--
-- Idempotent: CREATE OR REPLACE, no column or data changes.
-- Owner review required before apply (AGENTS.md migration gate).
-- ============================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_set_image_alt(
  p_product_id UUID,
  p_storage_path TEXT,
  p_alt TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_alt TEXT := NULLIF(btrim(COALESCE(p_alt, '')), '');
BEGIN
  PERFORM public.assert_admin();

  IF p_product_id IS NULL OR btrim(COALESCE(p_storage_path, '')) = '' THEN
    RAISE EXCEPTION 'invalid_image_path' USING ERRCODE = '22023';
  END IF;
  IF v_alt IS NOT NULL AND char_length(v_alt) > 200 THEN
    RAISE EXCEPTION 'alt_text_too_long' USING ERRCODE = '22023';
  END IF;

  UPDATE public.product_images
     SET alt_text = v_alt
   WHERE product_id = p_product_id
     AND storage_path = p_storage_path;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'image_not_found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_image_alt(UUID, TEXT, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_image_alt(UUID, TEXT, TEXT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_primary_image(
  p_product_id UUID,
  p_storage_path TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.assert_admin();

  IF p_product_id IS NULL OR btrim(COALESCE(p_storage_path, '')) = '' THEN
    RAISE EXCEPTION 'invalid_image_path' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1
      FROM public.product_images
     WHERE product_id = p_product_id
       AND storage_path = p_storage_path
  ) THEN
    RAISE EXCEPTION 'image_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- The chosen image takes slot 0; the rest keep their relative order
  -- behind it. created_at/id only break sort_order ties deterministically.
  WITH ordered AS (
    SELECT id,
           row_number() OVER (
             ORDER BY (storage_path = p_storage_path) DESC,
                      sort_order,
                      created_at,
                      id
           ) - 1 AS new_sort
      FROM public.product_images
     WHERE product_id = p_product_id
  )
  UPDATE public.product_images pi
     SET sort_order = o.new_sort,
         is_primary = (o.new_sort = 0)
    FROM ordered o
   WHERE pi.id = o.id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_primary_image(UUID, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_primary_image(UUID, TEXT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_product_images(
  p_product_id UUID,
  p_paths TEXT[]
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_alts JSONB;
BEGIN
  PERFORM public.assert_admin();
  IF p_product_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.products WHERE id = p_product_id) THEN
    RAISE EXCEPTION 'product_not_found' USING ERRCODE = 'P0002';
  END IF;
  IF p_paths IS NULL OR cardinality(p_paths) > 20 THEN
    RAISE EXCEPTION 'invalid_image_paths' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM unnest(p_paths) AS path
    WHERE path IS NULL
       OR btrim(path) = ''
       OR path !~ ('^product-images/' || p_product_id::TEXT || '/')
       OR (
         NOT EXISTS (
           SELECT 1
           FROM storage.objects o
           WHERE o.bucket_id = 'product-images'
             AND o.name = path
         )
         AND NOT EXISTS (
           SELECT 1
           FROM public.product_images existing
           WHERE existing.product_id = p_product_id
             AND existing.storage_path = path
         )
       )
  ) THEN
    RAISE EXCEPTION 'invalid_image_path' USING ERRCODE = '22023';
  END IF;
  IF cardinality(p_paths) <> (SELECT count(DISTINCT path) FROM unnest(p_paths) AS paths(path)) THEN
    RAISE EXCEPTION 'duplicate_image_path' USING ERRCODE = '22023';
  END IF;

  -- Snapshot alt text by path BEFORE the rows are replaced: the delete
  -- below would otherwise drop every caption on a reorder or upload.
  SELECT COALESCE(jsonb_object_agg(storage_path, alt_text), '{}'::JSONB)
    INTO v_alts
    FROM public.product_images
   WHERE product_id = p_product_id
     AND alt_text IS NOT NULL;

  DELETE FROM public.product_images WHERE product_id = p_product_id;
  INSERT INTO public.product_images
    (product_id, storage_path, sort_order, is_primary, alt_text)
  SELECT p_product_id,
         path,
         ordinality - 1,
         ordinality = 1,
         NULLIF(btrim(COALESCE(v_alts ->> path, '')), '')
  FROM unnest(p_paths) WITH ORDINALITY AS paths(path, ordinality);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_product_images(UUID, TEXT[])
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_product_images(UUID, TEXT[])
  TO authenticated;

COMMIT;
