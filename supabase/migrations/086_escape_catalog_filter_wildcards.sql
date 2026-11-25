-- ═══════════════════════════════════════════════════════════
-- 086_escape_catalog_filter_wildcards.sql
--
-- Search semantics / bounded-scan fix, NOT a SQL injection fix: every
-- query in 083/085 is parameter-bound and SECURITY INVOKER with a pinned
-- search_path. The defect is that a user-supplied `%`, `_` or `\` in
-- p_query / p_fabric_keyword is interpreted as an ILIKE wildcard, so the
-- search matches unrelated rows and can force a broad scan.
--
-- Re-creates catalog_filtered_products() with the SAME signature, return
-- shape, SECURITY INVOKER and search_path. The escape character itself is
-- escaped first, then % and _, and ESCAPE '\' is declared on every ILIKE.
-- Query text is capped at 100 characters before escaping so an unbounded
-- pattern cannot be built. Existing 083/085 callers keep working because
-- function identity is (name, argument types), not definition text.
-- ═══════════════════════════════════════════════════════════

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
  CROSS JOIN (
    SELECT
      replace(
        replace(
          replace(left(btrim(p_query), 100), '\', '\\'),
          '%', '\%'
        ),
        '_', '\_'
      ) AS needle,
      replace(
        replace(
          replace(left(btrim(p_fabric_keyword), 100), '\', '\\'),
          '%', '\%'
        ),
        '_', '\_'
      ) AS fabric
  ) q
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
      OR p.name ILIKE '%' || q.needle || '%' ESCAPE '\'
      OR coalesce(p.description, '') ILIKE '%' || q.needle || '%' ESCAPE '\'
      OR c.name ILIKE '%' || q.needle || '%' ESCAPE '\'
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
        AND coalesce(p.composition, '') ILIKE '%' || q.fabric || '%' ESCAPE '\'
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
