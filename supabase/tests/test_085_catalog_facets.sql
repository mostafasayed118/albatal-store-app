-- ═══════════════════════════════════════════════════════════
-- Proof: migration 085 — catalog_filtered_products + catalog_facets
-- Run AFTER applying 083 and 085, as the table owner (postgres).
-- Static/read-only. Every check RAISEs 'FAIL 085 …' on violation;
-- silence = pass.
-- UNKNOWN: not executed against a database; the manual checks at the
-- bottom need a seeded catalog.
-- ═══════════════════════════════════════════════════════════

DO $$
BEGIN
  IF to_regprocedure(
    'public.catalog_filtered_products(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)'
  ) IS NULL THEN
    RAISE EXCEPTION 'FAIL 085: catalog_filtered_products missing';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_proc p
     WHERE p.oid = to_regprocedure(
       'public.catalog_filtered_products(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)'
     )
       AND p.provolatile = 's'
       AND NOT p.prosecdef
       AND p.proconfig IS NOT NULL
       AND 'search_path=public' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'FAIL 085: helper must be STABLE, SECURITY INVOKER, search_path=public';
  END IF;
END $$;

DO $$
BEGIN
  IF to_regprocedure(
    'public.catalog_facets(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)'
  ) IS NULL THEN
    RAISE EXCEPTION 'FAIL 085: catalog_facets missing';
  END IF;
END $$;

DO $$
DECLARE
  v_type text;
BEGIN
  SELECT format_type(p.prorettype, NULL)
    INTO v_type
    FROM pg_proc p
   WHERE p.oid = to_regprocedure(
     'public.catalog_facets(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)'
   );

  IF v_type <> 'jsonb' THEN
    RAISE EXCEPTION 'FAIL 085: catalog_facets must return jsonb, got %', v_type;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_proc p
     WHERE p.oid = to_regprocedure(
       'public.catalog_facets(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)'
     )
       AND p.provolatile = 's'
       AND NOT p.prosecdef
       AND p.proconfig IS NOT NULL
       AND 'search_path=public' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'FAIL 085: catalog_facets must be STABLE, SECURITY INVOKER, search_path=public';
  END IF;
END $$;

-- 083's page function still exists with the same return shape after the
-- 085 re-creation on the shared helper.
DO $$
DECLARE
  v_shape text;
BEGIN
  SELECT string_agg(a.col, ',' ORDER BY a.ord) INTO v_shape
    FROM (
      SELECT ord,
             p.proargnames[ord] || ':' ||
             format_type(p.proallargtypes[ord], NULL) AS col
        FROM pg_proc p,
             generate_subscripts(p.proallargtypes, 1) AS ord
       WHERE p.oid = to_regprocedure(
         'public.catalog_page_ids(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text,text,text,integer,timestamptz,uuid,integer)'
       )
         AND p.proargmodes[ord] IN ('o', 't')
    ) a;

  IF v_shape <> 'id:uuid,name:text,base_price:integer,created_at:timestamp with time zone' THEN
    RAISE EXCEPTION 'FAIL 085: catalog_page_ids return shape changed: %', v_shape;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT has_function_privilege('anon',
       'public.catalog_facets(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 085: anon cannot execute catalog_facets';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.catalog_facets(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 085: authenticated cannot execute catalog_facets';
  END IF;
END $$;

-- Manual checks (commented; need a seeded catalog with >= 2 pages):
--   SELECT public.catalog_facets();
--     -> total = (SELECT count(*) FROM products WHERE is_active)
--     -> price_min/price_max match the whole active catalog
--     -> colors contains every in-stock active variant color
--   SELECT public.catalog_facets(p_color => '<one known colour>');
--     -> colors still lists ALL colours (colour facet excludes itself)
--     -> total/price bounds are narrowed by the colour filter
--   SELECT public.catalog_facets(p_category => '<one category>');
--     -> categories still counts every category (category facet excludes itself)
--   -- Cross-check that pages and facets agree:
--   WITH pages AS (
--     SELECT * FROM public.catalog_page_ids(p_limit => 100)
--   )
--   SELECT (SELECT count(*) FROM pages) <= (public.catalog_facets()->>'total')::int;
--     -> true (the first page is a subset of the facet total)
