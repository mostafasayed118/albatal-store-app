-- ============================================================
-- Migration 092: curated collections
-- ============================================================
-- The storefront has no way to group products into shopper-facing
-- collections (the plan's section 3): a collection is an ordered,
-- publishable set of products, and membership is replaced as a whole
-- from the admin editor.
--
--   collections          one row per curated set
--   collection_products  ordered membership, PK (collection, product)
--
-- Reads are public only for an active collection whose member products
-- are published; admins additionally read unpublished rows so the
-- console can list and edit them. Writes happen exclusively through the
-- SECURITY DEFINER RPCs below, both fail-closed behind assert_admin():
--
--   admin_upsert_collection(p_id, p_name, p_slug, p_description,
--                           p_image_url, p_sort_order, p_is_active)
--     * p_id NULL inserts, otherwise updates that row; missing raises
--       P0002. Text is trimmed and capped before it is stored.
--   admin_set_collection_active(p_id, p_is_active)
--     * publish-state toggle without re-sending the whole row.
--   admin_set_collection_products(p_collection_id, p_product_ids)
--     * replaces membership transactionally in the array's order.
--
-- Idempotent: CREATE TABLE/FUNCTION IF NOT EXISTS + CREATE OR REPLACE.
-- Owner review required before apply (AGENTS.md migration gate).
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.collections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  slug TEXT NOT NULL UNIQUE,
  description TEXT,
  image_url TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.collection_products (
  collection_id UUID NOT NULL
    REFERENCES public.collections(id) ON DELETE CASCADE,
  product_id UUID NOT NULL
    REFERENCES public.products(id) ON DELETE CASCADE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (collection_id, product_id)
);

CREATE INDEX IF NOT EXISTS collections_active_sort_idx
  ON public.collections (is_active, sort_order, name);

CREATE INDEX IF NOT EXISTS collection_products_collection_sort_idx
  ON public.collection_products (collection_id, sort_order);

CREATE INDEX IF NOT EXISTS collection_products_product_idx
  ON public.collection_products (product_id);

ALTER TABLE public.collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collection_products ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "collections_select_public" ON public.collections;
CREATE POLICY "collections_select_public"
  ON public.collections FOR SELECT
  USING (is_active = true);

DROP POLICY IF EXISTS "collections_admin_read" ON public.collections;
CREATE POLICY "collections_admin_read"
  ON public.collections FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE profiles.id = auth.uid()
        AND profiles.is_admin = true
    )
  );

DROP POLICY IF EXISTS "collection_products_select_public"
  ON public.collection_products;
CREATE POLICY "collection_products_select_public"
  ON public.collection_products FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.collections
      WHERE collections.id = collection_products.collection_id
        AND collections.is_active = true
    )
    AND EXISTS (
      SELECT 1 FROM public.products
      WHERE products.id = collection_products.product_id
        AND products.is_active = true
    )
  );

DROP POLICY IF EXISTS "collection_products_admin_read"
  ON public.collection_products;
CREATE POLICY "collection_products_admin_read"
  ON public.collection_products FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE profiles.id = auth.uid()
        AND profiles.is_admin = true
    )
  );

CREATE OR REPLACE FUNCTION public.admin_upsert_collection(
  p_id UUID,
  p_name TEXT,
  p_slug TEXT,
  p_description TEXT DEFAULT NULL,
  p_image_url TEXT DEFAULT NULL,
  p_sort_order INTEGER DEFAULT 0,
  p_is_active BOOLEAN DEFAULT true
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_name        TEXT := btrim(COALESCE(p_name, ''));
  v_slug        TEXT;
  v_description TEXT := NULLIF(btrim(COALESCE(p_description, '')), '');
  v_image_url   TEXT := NULLIF(btrim(COALESCE(p_image_url, '')), '');
  v_sort_order  INTEGER := GREATEST(COALESCE(p_sort_order, 0), 0);
  v_is_active   BOOLEAN := COALESCE(p_is_active, true);
  v_id          UUID := p_id;
BEGIN
  PERFORM public.assert_admin();

  IF v_name = '' THEN
    RAISE EXCEPTION 'collection name is required' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_name) > 120 THEN
    RAISE EXCEPTION 'collection name is too long' USING ERRCODE = '22023';
  END IF;

  v_slug := lower(btrim(COALESCE(NULLIF(btrim(p_slug), ''), v_name)));
  v_slug := regexp_replace(v_slug, '[^a-z0-9]+', '-', 'g');
  v_slug := btrim(v_slug, '-');
  IF v_slug = '' THEN
    v_slug := 'collection-' || substr(gen_random_uuid()::text, 1, 8);
  END IF;
  v_slug := left(v_slug, 120);

  IF v_description IS NOT NULL AND char_length(v_description) > 1000 THEN
    RAISE EXCEPTION 'collection description is too long' USING ERRCODE = '22023';
  END IF;
  IF v_image_url IS NOT NULL AND char_length(v_image_url) > 2048 THEN
    RAISE EXCEPTION 'collection image url is too long' USING ERRCODE = '22023';
  END IF;

  IF p_id IS NULL THEN
    -- Mirrors admin_create_category: a derived slug that already exists
    -- gets a short suffix instead of surfacing a raw unique violation.
    IF EXISTS (SELECT 1 FROM public.collections WHERE slug = v_slug) THEN
      v_slug := left(v_slug, 110) || '-' || substr(gen_random_uuid()::text, 1, 6);
    END IF;
    INSERT INTO public.collections
      (name, slug, description, image_url, sort_order, is_active)
    VALUES
      (v_name, v_slug, v_description, v_image_url, v_sort_order, v_is_active)
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.collections
       SET name = v_name,
           slug = v_slug,
           description = v_description,
           image_url = v_image_url,
           sort_order = v_sort_order,
           is_active = v_is_active
     WHERE id = p_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'collection_not_found' USING ERRCODE = 'P0002';
    END IF;
  END IF;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_upsert_collection(
  UUID, TEXT, TEXT, TEXT, TEXT, INTEGER, BOOLEAN
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_collection(
  UUID, TEXT, TEXT, TEXT, TEXT, INTEGER, BOOLEAN
) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_collection_active(
  p_id UUID,
  p_is_active BOOLEAN
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.assert_admin();

  IF p_id IS NULL THEN
    RAISE EXCEPTION 'invalid_collection_id' USING ERRCODE = '22023';
  END IF;

  UPDATE public.collections
     SET is_active = COALESCE(p_is_active, false)
   WHERE id = p_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'collection_not_found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_collection_active(UUID, BOOLEAN)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_collection_active(UUID, BOOLEAN)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_collection_products(
  p_collection_id UUID,
  p_product_ids UUID[]
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.assert_admin();

  IF p_collection_id IS NULL THEN
    RAISE EXCEPTION 'invalid_collection_id' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.collections WHERE id = p_collection_id
  ) THEN
    RAISE EXCEPTION 'collection_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- Validate members up front so an unknown id is a clear P0002 instead of
  -- a raw foreign-key violation; the delete below then cannot have run.
  IF EXISTS (
    SELECT 1
      FROM unnest(COALESCE(p_product_ids, ARRAY[]::UUID[])) AS incoming(product_id)
     WHERE product_id IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM public.products WHERE products.id = incoming.product_id
       )
  ) THEN
    RAISE EXCEPTION 'product_not_found' USING ERRCODE = 'P0002';
  END IF;

  -- Replace rather than diff: the editor sends the whole ordered list,
  -- and the delete + insert pair is one transaction (an invalid product
  -- id rolls the delete back too).
  DELETE FROM public.collection_products
   WHERE collection_id = p_collection_id;

  INSERT INTO public.collection_products
    (collection_id, product_id, sort_order)
  SELECT p_collection_id,
         ids.product_id,
         (ids.first_position - 1)::int
    FROM (
      SELECT product_id, MIN(position) AS first_position
        FROM unnest(COALESCE(p_product_ids, ARRAY[]::UUID[]))
             WITH ORDINALITY AS incoming(product_id, position)
       WHERE product_id IS NOT NULL
       GROUP BY product_id
    ) AS ids;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_collection_products(UUID, UUID[])
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_collection_products(UUID, UUID[])
  TO authenticated;

COMMIT;
