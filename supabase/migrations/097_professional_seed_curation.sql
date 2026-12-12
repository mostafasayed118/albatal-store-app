-- 097_professional_seed_curation.sql (remaining-work Phase 1)
--
-- Curates the live seed catalog (migrations 016 + 052) in place:
--   * sets products.color_name (added by 062 without backfill) to the
--     hero-image color when that color is exactly one of the product's
--     variant colors, so CatalogState.availableColors and the swatch
--     map resolve a curated name instead of the variant fallback;
--   * repairs one anomalous stock value (Silk Velvet Burgundy 1m read
--     251 live against a seed value of 5);
--   * renews the two 052 showcase flash sales, whose original 7-day
--     windows have expired, with the same discount percentages.
--
-- Repo-only until the owner applies it through the normal migration
-- window (staging first; this change does not touch production).
-- Numbers 094/095 are reserved by open PR #99 and are not on master;
-- 096 is the highest on master, so this file takes 097.
-- scripts/run_all_migrations.sql must be regenerated after this lands
-- (combine_migrations.ps1).
--
-- Idempotent: every statement is guarded so a re-run changes nothing.
-- Audit basis: docs/internal/SEED-AUDIT-2026-12-10.md (staging read,
-- 2026-12-10). Products bbbb0005, bbbb0006 and bbbb0009 are flagged
-- NEEDS IMAGE there (hero color matches no variant color); their
-- color_name intentionally stays NULL and their images are untouched.
-- No width_cm/gsm/sell_by_length values are invented: no source in
-- the repo documents per-product fabric specs, so those columns keep
-- their current NULL/false values until the owner supplies specs.

-- ─── Curated display colors (hero color = a listed variant color) ──
UPDATE public.products
SET color_name = 'Emerald'
WHERE id = 'bbbb0001-0001-0001-0001-000000000001'
  AND color_name IS DISTINCT FROM 'Emerald';

UPDATE public.products
SET color_name = 'Gold'
WHERE id = 'bbbb0002-0001-0001-0001-000000000002'
  AND color_name IS DISTINCT FROM 'Gold';

UPDATE public.products
SET color_name = 'Cream'
WHERE id = 'bbbb0003-0001-0001-0001-000000000003'
  AND color_name IS DISTINCT FROM 'Cream';

UPDATE public.products
SET color_name = 'White'
WHERE id = 'bbbb0004-0001-0001-0001-000000000004'
  AND color_name IS DISTINCT FROM 'White';

UPDATE public.products
SET color_name = 'Natural'
WHERE id = 'bbbb0007-0001-0001-0001-000000000007'
  AND color_name IS DISTINCT FROM 'Natural';

UPDATE public.products
SET color_name = 'Oatmeal'
WHERE id = 'bbbb0008-0001-0001-0001-000000000008'
  AND color_name IS DISTINCT FROM 'Oatmeal';

UPDATE public.products
SET color_name = 'Emerald'
WHERE id = 'cccc0001-0001-0001-0001-000000000001'
  AND color_name IS DISTINCT FROM 'Emerald';

UPDATE public.products
SET color_name = 'Gold'
WHERE id = 'cccc0002-0001-0001-0001-000000000002'
  AND color_name IS DISTINCT FROM 'Gold';

UPDATE public.products
SET color_name = 'Burgundy'
WHERE id = 'cccc0003-0001-0001-0001-000000000003'
  AND color_name IS DISTINCT FROM 'Burgundy';

-- ─── Anomalous stock repair (guarded on the anomalous value itself) ─
UPDATE public.product_variants
SET stock = 5
WHERE product_id = 'bbbb0005-0001-0001-0001-000000000005'
  AND size = '1m'
  AND color = 'Burgundy'
  AND stock = 251;

-- ─── Showcase flash sales renewal (052 percentages, 052 window shape) ─
INSERT INTO public.flash_sales (product_id, discount_pct, starts_at, ends_at, is_active)
SELECT 'cccc0001-0001-0001-0001-000000000001'::UUID, 15, now() - interval '1 day', now() + interval '7 days', true
WHERE EXISTS (SELECT 1 FROM public.products WHERE id = 'cccc0001-0001-0001-0001-000000000001')
  AND NOT EXISTS (
    SELECT 1 FROM public.flash_sales
    WHERE product_id = 'cccc0001-0001-0001-0001-000000000001'
      AND is_active
      AND starts_at <= now()
      AND ends_at > now()
  );

INSERT INTO public.flash_sales (product_id, discount_pct, starts_at, ends_at, is_active)
SELECT 'cccc0003-0001-0001-0001-000000000003'::UUID, 10, now() - interval '1 day', now() + interval '7 days', true
WHERE EXISTS (SELECT 1 FROM public.products WHERE id = 'cccc0003-0001-0001-0001-000000000003')
  AND NOT EXISTS (
    SELECT 1 FROM public.flash_sales
    WHERE product_id = 'cccc0003-0001-0001-0001-000000000003'
      AND is_active
      AND starts_at <= now()
      AND ends_at > now()
  );

-- ============================================================================
-- Rollback (manual, only if the curation must be reverted wholesale)
-- ============================================================================
-- UPDATE public.products SET color_name = NULL
-- WHERE id IN (
--   'bbbb0001-0001-0001-0001-000000000001', 'bbbb0002-0001-0001-0001-000000000002',
--   'bbbb0003-0001-0001-0001-000000000003', 'bbbb0004-0001-0001-0001-000000000004',
--   'bbbb0007-0001-0001-0001-000000000007', 'bbbb0008-0001-0001-0001-000000000008',
--   'cccc0001-0001-0001-0001-000000000001', 'cccc0002-0001-0001-0001-000000000002',
--   'cccc0003-0001-0001-0001-000000000003');
-- DELETE FROM public.flash_sales
-- WHERE product_id IN ('cccc0001-0001-0001-0001-000000000001',
--                      'cccc0003-0001-0001-0001-000000000003')
--   AND discount_pct IN (15, 10)
--   AND starts_at > now() - interval '2 days';
-- ============================================================================
