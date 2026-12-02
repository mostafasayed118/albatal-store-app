-- ═══════════════════════════════════════════════════════════
-- 087_escape_suggestion_wildcards.sql
--
-- Companions to 086 for the other ILIKE site: 083's search_suggestions().
-- Not a SQL injection fix: the query is parameter-bound, SECURITY INVOKER
-- and search_path-pinned. A user-supplied `%`, `_` or `\` was interpreted
-- as a wildcard, allowing unrelated names to rank and a broad scan.
-- Same signature and grants; escape the escape character first, then % and
-- _, declare ESCAPE '\', and cap the query at 100 characters.
-- ═══════════════════════════════════════════════════════════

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
  WITH needle AS (
    SELECT replace(
             replace(
               replace(left(btrim(q), 100), '\', '\\'),
               '%', '\%'
             ),
             '_', '\_'
           ) AS escaped
  )
  SELECT p.name
  FROM public.products p
  CROSS JOIN needle n
  WHERE p.name ILIKE '%' || n.escaped || '%' ESCAPE '\'
    AND lower(p.name) <> lower(trim(q))
    AND similarity(p.name, trim(q)) > 0.1
  ORDER BY similarity(p.name, trim(q)) DESC
  LIMIT greatest(1, least(coalesce(lim, 5), 20));
$$;

REVOKE ALL ON FUNCTION public.search_suggestions(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_suggestions(text, integer)
  TO anon, authenticated;
