-- ═══════════════════════════════════════════════════════════
-- 083_catalog_pagination.sql
-- Keyset catalog pagination + server-side search/filter/sort.
--
-- DESIGN NOTE (EXPLAIN-friendly)
--   * Keyset, never OFFSET: every page is served by an index range scan
--     on (is_active, sort_column, id). OFFSET would re-walk every skipped
--     row and drift when products are inserted mid-scroll.
--   * Stable total order: the active sort column is followed by the id
--     tie-breaker, so equal prices/names/created_at values can never
--     repeat or skip a row.
--   * The client asks for limit + 1 and treats the extra row as
--     has_more; it sends the last kept row back as the cursor.
--   * The function returns ids + sort values only. The client fetches
--     the full product rows (variants/images) for those ids in one
--     second query, preserving the existing ProductCodec shape.
--   * RLS stays in force: SECURITY INVOKER, search_path pinned to public.
--   * Reuses the existing name trigram index from 055 (re-created
--     idempotently here so 083 is self-contained).
--
-- Expected plan shape:
--   Index Scan using idx_products_active_name_id (or _price_id /
--   _created_id) with a filter on the OTHER facets; no Sort node for
--   the default/name/price/newest paths when the matching index is used.
-- ═══════════════════════════════════════════════════════════

CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Keyset indexes. Partial on is_active keeps the hot path small.
CREATE INDEX IF NOT EXISTS idx_products_active_name_id
  ON public.products (name, id)
  WHERE is_active;

CREATE INDEX IF NOT EXISTS idx_products_active_price_id
  ON public.products (base_price, id)
  WHERE is_active;

CREATE INDEX IF NOT EXISTS idx_products_active_created_id
  ON public.products (created_at DESC, id DESC)
  WHERE is_active;

CREATE INDEX IF NOT EXISTS idx_products_name_trgm
  ON public.products USING gin (name gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_variants_product_stock
  ON public.product_variants (product_id, stock)
  WHERE is_active;

CREATE INDEX IF NOT EXISTS idx_variants_product_color
  ON public.product_variants (product_id, color)
  WHERE is_active;

-- Server-side fuzzy suggestions. Idempotent copy of 055 so applying 083
-- alone gives the client a working RPC; 055 remains the original proposal.
CREATE OR REPLACE FUNCTION public.search_suggestions(
  q text,
  lim integer DEFAULT 5
)
RETURNS TABLE (name text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT p.name
  FROM public.products p
  WHERE p.name ILIKE '%' || q || '%'
    AND lower(p.name) <> lower(trim(q))
    AND similarity(p.name, trim(q)) > 0.1
  ORDER BY similarity(p.name, trim(q)) DESC
  LIMIT greatest(1, least(coalesce(lim, 5), 20));
$$;

REVOKE ALL ON FUNCTION public.search_suggestions(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_suggestions(text, integer)
  TO anon, authenticated;

-- One keyset page. All filter params are nullable/empty-tolerant; the
-- client passes its current CatalogFilters on every page request.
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
  SELECT p.id, p.name, p.base_price, p.created_at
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
    )
    AND (
      p_cursor_id IS NULL
      OR (
        p_sort IN ('featured', 'name')
        AND p_cursor_name IS NOT NULL
        AND (
          p.name > p_cursor_name
          OR (p.name = p_cursor_name AND p.id > p_cursor_id)
        )
      )
      OR (
        p_sort = 'price_asc'
        AND p_cursor_price IS NOT NULL
        AND (
          p.base_price > p_cursor_price
          OR (p.base_price = p_cursor_price AND p.id > p_cursor_id)
        )
      )
      OR (
        p_sort = 'price_desc'
        AND p_cursor_price IS NOT NULL
        AND (
          p.base_price < p_cursor_price
          OR (p.base_price = p_cursor_price AND p.id > p_cursor_id)
        )
      )
      OR (
        p_sort = 'newest'
        AND p_cursor_created IS NOT NULL
        AND (
          p.created_at < p_cursor_created
          OR (p.created_at = p_cursor_created AND p.id < p_cursor_id)
        )
      )
    )
  ORDER BY
    CASE WHEN p_sort IN ('featured', 'name') THEN p.name END ASC,
    CASE WHEN p_sort = 'price_asc' THEN p.base_price END ASC,
    CASE WHEN p_sort = 'price_desc' THEN p.base_price END DESC,
    CASE WHEN p_sort = 'newest' THEN p.created_at END DESC,
    CASE WHEN p_sort = 'newest' THEN NULL ELSE p.id END ASC,
    CASE WHEN p_sort = 'newest' THEN p.id END DESC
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
  'Keyset catalog page (083): server-side category/text/price/color/rating/'
  'stock/sell-by-length/remnant/weight/width/fabric filters, stable sort + '
  'id tie-breaker, limit+1 for has_more. SECURITY INVOKER so products RLS '
  'stays in force.';
