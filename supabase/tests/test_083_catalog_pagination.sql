-- ═══════════════════════════════════════════════════════════
-- Proof: migration 083 — catalog_page_ids + search_suggestions
-- Run AFTER applying 083, as the table owner (postgres).
-- Static/read-only. Every check RAISEs 'FAIL 083 …' on violation;
-- silence = pass. NOT EXECUTED against any database in this session.
-- ═══════════════════════════════════════════════════════════

DO $$
BEGIN
  IF to_regprocedure(
    'public.catalog_page_ids(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text,text,text,integer,timestamptz,uuid,integer)'
  ) IS NULL THEN
    RAISE EXCEPTION 'FAIL 083: catalog_page_ids missing';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_proc p
     WHERE p.oid = to_regprocedure(
       'public.catalog_page_ids(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text,text,text,integer,timestamptz,uuid,integer)'
     )
       AND p.provolatile = 's'
       AND NOT p.prosecdef
       AND p.proconfig IS NOT NULL
       AND 'search_path=public' = ANY (p.proconfig)
  ) THEN
    RAISE EXCEPTION 'FAIL 083: catalog_page_ids must be STABLE, SECURITY INVOKER, search_path=public';
  END IF;
END $$;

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
    RAISE EXCEPTION 'FAIL 083: unexpected return shape %', v_shape;
  END IF;
END $$;

DO $$
BEGIN
  IF to_regprocedure('public.search_suggestions(text,integer)') IS NULL THEN
    RAISE EXCEPTION 'FAIL 083: search_suggestions missing';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT has_function_privilege('anon',
       'public.catalog_page_ids(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text,text,text,integer,timestamptz,uuid,integer)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 083: anon cannot execute catalog_page_ids';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.catalog_page_ids(text,text,integer,integer,text,numeric,boolean,boolean,boolean,text,text,text,text,text,integer,timestamptz,uuid,integer)',
       'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL 083: authenticated cannot execute catalog_page_ids';
  END IF;
END $$;

-- Manual keyset check (commented; needs a seeded database):
--   SELECT * FROM public.catalog_page_ids(p_limit => 3);
--   SELECT * FROM public.catalog_page_ids(
--     p_sort => 'price_asc',
--     p_cursor_price => 10000,
--     p_cursor_id => '<last id>',
--     p_limit => 3
--   );
-- The second call must contain no row at or before the cursor pair.
