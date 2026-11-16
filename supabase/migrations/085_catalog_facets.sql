-- ═══════════════════════════════════════════════════════════
-- 085_catalog_facets.sql
-- Server-side facet values for the catalog filters.
--
-- PROBLEM: after 083 the grid is paged, but the price slider, the colour
-- chips and the category counts were still derived from the loaded pages.
-- With more than one page those values are either wrong (a colour that
-- exists only on page 3 is missing) or jumpy (bounds change while scrolling).
--
-- DESIGN
--   * One shared helper, catalog_filtered_products(), owns every filter
--     predicate. catalog_page_ids() is re-created on top of it, so a page
--     and its facets literally cannot disagree about a filter.
--   * catalog_facets() calls the helper four times, each time omitting the
--     facet's OWN dimension where that makes sense:
--       - price bounds: all filters except min/max price
--       - colours:      all filters except colour
--       - categories:   all filters except category
--       - total:        every filter
--     This is the standard "facet counts exclude their own filter" rule;
--     it keeps a slider from collapsing to the current selection.
--   * SECURITY INVOKER + search_path pinned: products RLS stays in force.
--   * Returns jsonb so the client needs one round-trip:
--       { total, price_min, price_max, colors: [..], categories: {name: n} }
--   * Colours mean AVAILABLE colours: active variants with stock > 0,
--     matching the "available colours" wording in the filter sheet.
--
-- INDEX JUSTIFICATION
--   083 already added the partial keyset indexes on (name,id),
--   (base_price,id), (created_at,id) and the variant (product_id,stock) /
--   (product_id,color) indexes. The only new access path here is grouping
--   the filtered set by category_id for the category counts, so one partial
--   index is added; min/max price reuses the 083 price index, and the
--   colour facet reuses the variant stock index.
-- ═══════════════════════════════════════════════════════════

CREATE INDEX IF NOT EXISTS idx_products_active_category_id
  ON public.products (category_id, id)
  WHERE is_active;

-- The single source of truth for catalog filter semantics.
CREATE OR REPLACE FUNCTION public.catalog_filtered_products(
  p_query text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_min_price integer DEFAULT NULL,
  p_max_price integer DEFAULT NULL,
  p_color text DEFAULT NULL,
  p_min_rating numeric DEFAULT NULL,
  p_in_stock boolean DEFAULT false,
  p_sell_by_length boolean DEFAULT false,
  p_remnants boolean DEFAULT false,
  p_weight text DEFAULT 'any',
  p_width text DEFAULT 'any',
  p_fabric_keyword text DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  name text,
  base_price integer,
  created_at timestamptz,
  category_id uuid,
  category_name text,
  color_name text,
  gsm integer,
  width_cm numeric,
  composition text,
  sell_by_length boolean
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT
    p.id,
    p.name,
    p.base_price,
    p.created_at,
    p.category_id,
    c.name AS category_name,
    p.color_name,
    p.gsm,
    p.width_cm,
    p.composition,
    p.sell_by_length
  FROM public.products p
  JOIN public.categories c ON c.id = p.category_id
  WHERE p.is_active
    AND (
      p_category IS NULL
      OR btrim(p_category) = ''
      OR p_category = 'All'
      OR c.name = p_category
    )
    AND (
      p_query IS NULL
      OR btrim(p_query) = ''
      OR p.name ILIKE '%' || btrim(p_query) || '%'
      OR coalesce(p.description, '') ILIKE '%' || btrim(p_query) || '%'
      OR c.name ILIKE '%' || btrim(p_query) || '%'
    )
    AND (p_min_price IS NULL OR p.base_price >= p_min_price)
    AND (p_max_price IS NULL OR p.base_price <= p_max_price)
    AND (
      p_color IS NULL
      OR btrim(p_color) = ''
      OR p.color_name = p_color
      OR EXISTS (
        SELECT 1 FROM public.product_variants pv
        WHERE pv.product_id = p.id
          AND pv.is_active
          AND pv.color = p_color
      )
    )
    AND (p_min_rating IS NULL OR p.rating >= p_min_rating)
    AND (
      NOT p_in_stock
      OR EXISTS (
        SELECT 1 FROM public.product_variants pv
        WHERE pv.product_id = p.id
          AND pv.is_active
          AND pv.stock > 0
      )
    )
    AND (NOT p_sell_by_length OR p.sell_by_length)
    AND (
      NOT p_remnants
      OR EXISTS (
        SELECT 1 FROM public.product_variants pv
        WHERE pv.product_id = p.id
          AND pv.is_active
          AND pv.is_remnant
          AND pv.stock > 0
      )
    )
    AND (
      p_weight IS NULL
      OR p_weight = 'any'
      OR (p_weight = 'light' AND p.gsm IS NOT NULL AND p.gsm < 150)
      OR (p_weight = 'medium' AND p.gsm >= 150 AND p.gsm <= 300)
      OR (p_weight = 'heavy' AND p.gsm > 300)
      OR (p_weight = 'unspecified' AND p.gsm IS NULL)
    )
    AND (
      p_width IS NULL
      OR p_width = 'any'
      OR (p_width = 'narrow' AND p.width_cm IS NOT NULL AND p.width_cm < 150)
      OR (p_width = 'standard' AND p.width_cm = 150)
      OR (p_width = 'wide' AND p.width_cm > 150)
      OR (p_width = 'unspecified' AND p.width_cm IS NULL)
    )
    AND (
      p_fabric_keyword IS NULL
      OR btrim(p_fabric_keyword) = ''
      OR (
        lower(btrim(p_fabric_keyword)) = ANY (
          ARRAY['cotton','linen','silk','wool','polyester','velvet','chiffon','denim']
        )
        AND coalesce(p.composition, '') ILIKE '%' || btrim(p_fabric_keyword) || '%'
      )
    );
$$;

REVOKE ALL ON FUNCTION public.catalog_filtered_products(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.catalog_filtered_products(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text
) TO anon, authenticated;

-- Re-created on the shared helper; signature, return shape, cursor rules
-- and sort order are identical to 083.
CREATE OR REPLACE FUNCTION public.catalog_page_ids(
  p_query text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_min_price integer DEFAULT NULL,
  p_max_price integer DEFAULT NULL,
  p_color text DEFAULT NULL,
  p_min_rating numeric DEFAULT NULL,
  p_in_stock boolean DEFAULT false,
  p_sell_by_length boolean DEFAULT false,
  p_remnants boolean DEFAULT false,
  p_weight text DEFAULT 'any',
  p_width text DEFAULT 'any',
  p_fabric_keyword text DEFAULT NULL,
  p_sort text DEFAULT 'featured',
  p_cursor_name text DEFAULT NULL,
  p_cursor_price integer DEFAULT NULL,
  p_cursor_created timestamptz DEFAULT NULL,
  p_cursor_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 24
)
RETURNS TABLE (
  id uuid,
  name text,
  base_price integer,
  created_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT f.id, f.name, f.base_price, f.created_at
  FROM public.catalog_filtered_products(
    p_query, p_category, p_min_price, p_max_price, p_color, p_min_rating,
    p_in_stock, p_sell_by_length, p_remnants, p_weight, p_width,
    p_fabric_keyword
  ) f
  WHERE (
    p_cursor_id IS NULL
    OR (
      p_sort IN ('featured', 'name')
      AND p_cursor_name IS NOT NULL
      AND (
        f.name > p_cursor_name
        OR (f.name = p_cursor_name AND f.id > p_cursor_id)
      )
    )
    OR (
      p_sort = 'price_asc'
      AND p_cursor_price IS NOT NULL
      AND (
        f.base_price > p_cursor_price
        OR (f.base_price = p_cursor_price AND f.id > p_cursor_id)
      )
    )
    OR (
      p_sort = 'price_desc'
      AND p_cursor_price IS NOT NULL
      AND (
        f.base_price < p_cursor_price
        OR (f.base_price = p_cursor_price AND f.id > p_cursor_id)
      )
    )
    OR (
      p_sort = 'newest'
      AND p_cursor_created IS NOT NULL
      AND (
        f.created_at < p_cursor_created
        OR (f.created_at = p_cursor_created AND f.id < p_cursor_id)
      )
    )
  )
  ORDER BY
    CASE WHEN p_sort IN ('featured', 'name') THEN f.name END ASC,
    CASE WHEN p_sort = 'price_asc' THEN f.base_price END ASC,
    CASE WHEN p_sort = 'price_desc' THEN f.base_price END DESC,
    CASE WHEN p_sort = 'newest' THEN f.created_at END DESC,
    CASE WHEN p_sort = 'newest' THEN NULL ELSE f.id END ASC,
    CASE WHEN p_sort = 'newest' THEN f.id END DESC
  LIMIT greatest(1, least(coalesce(p_limit, 24), 100)) + 1;
$$;

REVOKE ALL ON FUNCTION public.catalog_page_ids(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text, text, text, integer, timestamptz, uuid, integer
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.catalog_page_ids(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text, text, text, integer, timestamptz, uuid, integer
) TO anon, authenticated;

COMMENT ON FUNCTION public.catalog_page_ids(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text, text, text, integer, timestamptz, uuid, integer
) IS
  'Keyset catalog page (083/085): filters live in catalog_filtered_products '
  'so pages and facets share one predicate; SECURITY INVOKER keeps RLS.';

-- Facet values for the current filters. Each scope omits its own dimension.
CREATE OR REPLACE FUNCTION public.catalog_facets(
  p_query text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_min_price integer DEFAULT NULL,
  p_max_price integer DEFAULT NULL,
  p_color text DEFAULT NULL,
  p_min_rating numeric DEFAULT NULL,
  p_in_stock boolean DEFAULT false,
  p_sell_by_length boolean DEFAULT false,
  p_remnants boolean DEFAULT false,
  p_weight text DEFAULT 'any',
  p_width text DEFAULT 'any',
  p_fabric_keyword text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  WITH base AS (
    SELECT * FROM public.catalog_filtered_products(
      p_query, p_category, p_min_price, p_max_price, p_color, p_min_rating,
      p_in_stock, p_sell_by_length, p_remnants, p_weight, p_width,
      p_fabric_keyword
    )
  ),
  price_scope AS (
    SELECT * FROM public.catalog_filtered_products(
      p_query, p_category, NULL, NULL, p_color, p_min_rating,
      p_in_stock, p_sell_by_length, p_remnants, p_weight, p_width,
      p_fabric_keyword
    )
  ),
  color_scope AS (
    SELECT * FROM public.catalog_filtered_products(
      p_query, p_category, p_min_price, p_max_price, NULL, p_min_rating,
      p_in_stock, p_sell_by_length, p_remnants, p_weight, p_width,
      p_fabric_keyword
    )
  ),
  category_scope AS (
    SELECT * FROM public.catalog_filtered_products(
      p_query, NULL, p_min_price, p_max_price, p_color, p_min_rating,
      p_in_stock, p_sell_by_length, p_remnants, p_weight, p_width,
      p_fabric_keyword
    )
  )
  SELECT jsonb_build_object(
    'total', (SELECT count(*) FROM base),
    'price_min', COALESCE((SELECT min(base_price) FROM price_scope), 0),
    'price_max', COALESCE((SELECT max(base_price) FROM price_scope), 0),
    'colors', COALESCE((
      SELECT jsonb_agg(color ORDER BY color)
      FROM (
        SELECT DISTINCT pv.color
        FROM public.product_variants pv
        JOIN color_scope s ON s.id = pv.product_id
        WHERE pv.is_active
          AND pv.stock > 0
          AND btrim(pv.color) <> ''
      ) colors
    ), '[]'::jsonb),
    'categories', COALESCE((
      SELECT jsonb_object_agg(category_name, product_count)
      FROM (
        SELECT category_name, count(*) AS product_count
        FROM category_scope
        GROUP BY category_name
      ) counts
    ), '{}'::jsonb)
  );
$$;

REVOKE ALL ON FUNCTION public.catalog_facets(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.catalog_facets(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text
) TO anon, authenticated;

COMMENT ON FUNCTION public.catalog_facets(
  text, text, integer, integer, text, numeric, boolean, boolean,
  boolean, text, text, text
) IS
  'Catalog facet values (085): total, price bounds, available colours and '
  'per-category counts for the current filters, each facet excluding its own '
  'dimension. SECURITY INVOKER; products RLS stays in force.';
