# Case study — Al Batal Elite (portfolio-facing)

## Problem

A fabric-commerce product needed both a customer storefront and a full admin
back office, in Arabic and English, with server-authoritative pricing and
payments, offline-tolerant local state, and a quality bar that could be proven
rather than asserted. The repository was public before a release scan was done,
which changed the release order: credentials first, then history analysis, then
packaging.

## Architecture decisions and tradeoffs

| Decision | Why | Tradeoff |
|---|---|---|
| Feature-first Clean Architecture with domain ports | Cubits stay testable; data adapters can be replaced by fakes without touching UI | More files and interfaces than a single-layer app |
| Cubit/BLoC with `Result<T>` and `AppError.code` | One consistent state/error contract; failures map to localized copy at the render site | Boilerplate in state classes and `copyWith` |
| GetIt only in the composition root | No service location inside widgets; DIP preserved | Route builders must pass dependencies explicitly |
| `Money` as integer minor units | Avoids floating-point drift and matches Postgres `INTEGER` cents | No decimal type ergonomics |
| Server-owned checkout RPC | Client cannot be trusted for price or stock | Requires live backend to exercise; client tests use fakes |
| Local-first cart/wishlist/addresses with cloud sync ports | Usable offline; interfaces allow later Supabase implementations | Two persistence paths during transition |
| SVG runtime assets with one brand-PNG exception | Small, crisp assets and an enforced asset rule | Raster product photos must be remote URLs |
| Split admin Cubits per page (25 → 2 `setState` data call sites) | Removes business logic from widgets without growing `AdminCubit` | Five new cubits and their test suites |
| Keep git history, rotate credentials (Option A) | No secret-class value was found in history; the known exposures were chat pastes that a rewrite would not fix | History still contains internal docs, so they were untracked going forward |
| Path-filtered iOS CI in its own workflow | macOS runners bill ~10x on private repos | An extra workflow file and duplicated trigger block |
| Per-ABI split + obfuscation + icon tree-shaking | Smaller, harder-to-reverse release artifacts; split debug info stays local | Symbol files must be preserved externally for deobfuscation |

## What was verified

| Claim | Evidence |
|---|---|
| 2,352 unit/widget tests pass; 98.6583% line coverage | `docs/internal/PHASE8_REPORT.md` |
| `flutter analyze` clean; format 0 changed | `docs/internal/PHASE8_REPORT.md` |
| ARB parity en 632 / ar 632 | `docs/internal/PHASE8_REPORT.md` |
| Five end-to-end flows pass on Windows desktop | `docs/internal/PHASE5_REPORT.md`, `docs/internal/PHASE6_REPORT.md` |
| Release APKs measured at 25.58 / 27.91 / 29.36 MB with SHA-256 hashes | `docs/internal/PHASE8_REPORT.md` |
| 36 golden cases written; no Windows-rendered baselines committed | `docs/TESTING.md` |
| Full-history scan: 133 refs / 822 commits / 0 secret-class hits | `docs/internal/HISTORY_SCAN_REPORT.md` |
| Admin `setState` data logic reduced 25 → 2 with an architecture guardrail | `docs/internal/PHASE6_REPORT.md` |

## What is UNKNOWN (not verified)

- Migrations 083/084/085 are **NOT applied** to any Supabase project; the
  backend features behind them are not live.
- **Staging smoke** is UNKNOWN — owner-only, never run by the agent.
- **Goldens:** 36 cases exist, but **0 baselines**; Linux CI update workflow has
  never been run.
- **iOS CI** and `integration.yml` have never run on GitHub; live trigger
  behaviour is UNKNOWN until their first runs.
- No real-device performance profile and no iOS runtime verification.
- The Arabic invoice was visually checked from a locally generated fake-order
  PDF (correct shaping), never opened from staging.
- Whether the pre-existing local signing config is the intended production
  keystore; whether exposed credentials were misused (provider dashboards only).

No claim in this document exceeds the linked evidence.
