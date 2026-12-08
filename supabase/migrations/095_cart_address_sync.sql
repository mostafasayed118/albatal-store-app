-- ============================================================
-- Migration 095: cloud sync for the cart and the address book
-- ============================================================
-- Both tables already exist (001/002), so this migration is ADDITIVE:
-- it adds the columns the client-side sync needs and re-asserts the
-- owner-only RLS + updated_at triggers idempotently.
--
--   addresses   + phone (the Address entity field; '' = legacy row)
--   cart_items  + product_id / color / length / sample (the client cart
--                 line identity) and quantity 1..99. variant_id becomes
--                 nullable: the app cart is product-line based, while
--                 legacy rows keep their variant reference.
--
-- Deviation from the brief: the existing cart_items primary key is the
-- surrogate id and UNIQUE(user_id, variant_id). The identity fields are
-- enforced with a partial UNIQUE INDEX (product lines only) instead of a
-- new PK, which would require dropping the legacy constraint. Documented
-- in the task report.
--
-- Idempotent: ADD COLUMN IF NOT EXISTS, DROP POLICY/TRIGGER IF EXISTS,
-- CREATE INDEX IF NOT EXISTS. Owner review required before apply.
-- ============================================================

BEGIN;

-- ─── addresses: phone ────────────────────────────────────────────────
ALTER TABLE public.addresses
  ADD COLUMN IF NOT EXISTS phone TEXT NOT NULL DEFAULT '';

-- ─── cart_items: product-line identity ───────────────────────────────
ALTER TABLE public.cart_items
  ADD COLUMN IF NOT EXISTS product_id UUID
    REFERENCES public.products(id) ON DELETE CASCADE;
ALTER TABLE public.cart_items
  ADD COLUMN IF NOT EXISTS color TEXT NOT NULL DEFAULT '';
ALTER TABLE public.cart_items
  ADD COLUMN IF NOT EXISTS length TEXT NOT NULL DEFAULT '';
ALTER TABLE public.cart_items
  ADD COLUMN IF NOT EXISTS sample BOOLEAN NOT NULL DEFAULT false;

-- Legacy rows keep their variant; product-line rows have no variant.
ALTER TABLE public.cart_items ALTER COLUMN variant_id DROP NOT NULL;

-- Quantity range for new writes. NOT VALID: legacy rows are not
-- re-checked (a pre-existing row above 99 must not fail the migration)
-- but every INSERT/UPDATE is enforced.
DO $$ BEGIN
  ALTER TABLE public.cart_items
    ADD CONSTRAINT cart_items_quantity_range
    CHECK (quantity BETWEEN 1 AND 99) NOT VALID;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- One row per identity line. Partial: legacy variant rows (NULL
-- product_id) keep their UNIQUE(user_id, variant_id) semantics.
CREATE UNIQUE INDEX IF NOT EXISTS cart_items_identity_uidx
  ON public.cart_items (user_id, product_id, color, length, sample)
  WHERE product_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS cart_items_product_idx
  ON public.cart_items (product_id)
  WHERE product_id IS NOT NULL;

-- ─── RLS: owner-only (re-asserted idempotently) ──────────────────────
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cart_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "addresses_select_own" ON public.addresses;
CREATE POLICY "addresses_select_own"
  ON public.addresses FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "addresses_insert_own" ON public.addresses;
CREATE POLICY "addresses_insert_own"
  ON public.addresses FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "addresses_update_own" ON public.addresses;
CREATE POLICY "addresses_update_own"
  ON public.addresses FOR UPDATE
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "addresses_delete_own" ON public.addresses;
CREATE POLICY "addresses_delete_own"
  ON public.addresses FOR DELETE
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "cart_select_own" ON public.cart_items;
CREATE POLICY "cart_select_own"
  ON public.cart_items FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "cart_insert_own" ON public.cart_items;
CREATE POLICY "cart_insert_own"
  ON public.cart_items FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "cart_update_own" ON public.cart_items;
CREATE POLICY "cart_update_own"
  ON public.cart_items FOR UPDATE
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "cart_delete_own" ON public.cart_items;
CREATE POLICY "cart_delete_own"
  ON public.cart_items FOR DELETE
  USING (auth.uid() = user_id);

-- ─── updated_at triggers (shared helper from 001) ───────────────────
DROP TRIGGER IF EXISTS set_addresses_updated_at ON public.addresses;
CREATE TRIGGER set_addresses_updated_at
  BEFORE UPDATE ON public.addresses
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at();

DROP TRIGGER IF EXISTS set_cart_items_updated_at ON public.cart_items;
CREATE TRIGGER set_cart_items_updated_at
  BEFORE UPDATE ON public.cart_items
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at();

COMMIT;
