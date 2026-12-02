-- ============================================================
-- Migration 088: admin category write paths
-- ============================================================
-- Verified gap: categories has been read-only for the admin UI since
-- 001_initial_schema (no INSERT/UPDATE RPC, and the admin UI says so in
-- admin_categories_page.dart). The Stitch frames 39/40 promise add,
-- edit and publish-state control.
--
-- Two RPCs, both fail closed behind assert_admin():
--   admin_create_category(p_name, p_slug?, p_sort_order)
--     * slug is derived from the name when omitted (lowercase ASCII,
--       non-alphanumerics collapsed to '-'), and uniquified with a short
--       suffix instead of surfacing a raw unique-violation to the admin.
--     * duplicate names raise 23505 with a stable message the client maps.
--   admin_update_category(p_id, p_name, p_slug, p_is_active, p_sort_order)
--     * updates exactly those five columns; missing id raises P0002.
--
-- Deliberately NOT included: delete. products.category_id is
-- ON DELETE RESTRICT (001:35), so deleting a used category fails at the
-- database; a UI that offers it would be a trap.
--
-- Idempotent: CREATE OR REPLACE. Additive only.
-- Owner review required before apply (AGENTS.md migration gate).
-- ============================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_create_category(
  p_name TEXT,
  p_slug TEXT DEFAULT NULL,
  p_sort_order INTEGER DEFAULT 0
) RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_name TEXT := btrim(COALESCE(p_name, ''));
  v_slug TEXT;
  v_id   UUID;
BEGIN
  PERFORM public.assert_admin();

  IF v_name = '' THEN
    RAISE EXCEPTION 'category name is required' USING ERRCODE = '22023';
  END IF;

  v_slug := btrim(COALESCE(NULLIF(btrim(p_slug), ''), v_name));
  v_slug := lower(v_slug);
  v_slug := regexp_replace(v_slug, '[^a-z0-9]+', '-', 'g');
  v_slug := btrim(v_slug, '-');
  IF v_slug = '' THEN
    v_slug := 'category-' || substr(gen_random_uuid()::text, 1, 8);
  END IF;
  IF EXISTS (SELECT 1 FROM public.categories WHERE slug = v_slug) THEN
    v_slug := v_slug || '-' || substr(gen_random_uuid()::text, 1, 6);
  END IF;

  INSERT INTO public.categories (name, slug, sort_order, is_active)
  VALUES (v_name, v_slug, GREATEST(COALESCE(p_sort_order, 0), 0), true)
  RETURNING id INTO v_id;

  RETURN v_id;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'a category with that name already exists'
      USING ERRCODE = '23505';
END;
$$;

REVOKE ALL ON FUNCTION public.admin_create_category(TEXT, TEXT, INTEGER)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_category(TEXT, TEXT, INTEGER)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_category(
  p_id UUID,
  p_name TEXT,
  p_slug TEXT,
  p_is_active BOOLEAN,
  p_sort_order INTEGER
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_name TEXT := btrim(COALESCE(p_name, ''));
  v_slug TEXT := btrim(COALESCE(p_slug, ''));
BEGIN
  PERFORM public.assert_admin();

  IF v_name = '' THEN
    RAISE EXCEPTION 'category name is required' USING ERRCODE = '22023';
  END IF;
  IF v_slug = '' THEN
    RAISE EXCEPTION 'category slug is required' USING ERRCODE = '22023';
  END IF;

  UPDATE public.categories
     SET name       = v_name,
         slug       = lower(v_slug),
         is_active  = COALESCE(p_is_active, is_active),
         sort_order = GREATEST(COALESCE(p_sort_order, sort_order), 0)
   WHERE id = p_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'category not found' USING ERRCODE = 'P0002';
  END IF;
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'a category with that name or slug already exists'
      USING ERRCODE = '23505';
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_category(UUID, TEXT, TEXT, BOOLEAN, INTEGER)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_category(UUID, TEXT, TEXT, BOOLEAN, INTEGER)
  TO authenticated;

COMMIT;
