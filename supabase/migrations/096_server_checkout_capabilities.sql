-- 096_server_checkout_capabilities.sql (P1-18)
--
-- Server-driven checkout capabilities (repo-only — NOT applied by
-- this change; the owner applies it through the normal migration
-- window).
--
-- Numbers 094/095 are reserved by open PR #99 (feat/product-gaps:
-- restock notifications + cart/address sync), so this file takes
-- the next free number to avoid a duplicate-sequence collision
-- when both land. scripts/run_all_migrations.sql must be
-- regenerated after this lands (combine_migrations.ps1).
--
-- Seeds the three app_config keys the client resolves via
-- ServerCheckoutCapabilities.fromConfigValues:
--   sample_checkout_enabled   'true'     (sample checkout gate, 077)
--   metered_checkout_enabled  'true'     (metered checkout gate, 077)
--   wholesale_tiers           '25:10,10:5' (meters:percent pairs,
--                               descending ladder order on the wire)
--
-- The seeded values are exactly the pre-P1-18 compile-time client
-- constants, so applying this migration is behavior-neutral until
-- an admin edits app_config. The create_checkout_order RPC (078)
-- remains the sole pricing authority: these keys drive only the
-- client-side gates and the estimate ladder the RPC cross-checks.

INSERT INTO public.app_config (key, value) VALUES
  ('sample_checkout_enabled', 'true'),
  ('metered_checkout_enabled', 'true'),
  ('wholesale_tiers', '25:10,10:5')
ON CONFLICT (key) DO NOTHING;
