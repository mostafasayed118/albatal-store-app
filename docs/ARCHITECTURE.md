# Architecture — Al Batal Elite

Diagram in Mermaid (the repo previously had no diagram format; Mermaid is used
here so it renders on GitHub without extra tooling). Every box below is backed
by a real module path; ASCII-only node labels are used for Mermaid compatibility.

```mermaid
flowchart TB
  subgraph Entry["Entry and composition root"]
    MAIN["main.dart / bootstrap.dart<br/>lib/main.dart"]
    APP["AlBatalApp<br/>lib/app.dart"]
    DI["GetIt registrations<br/>lib/shared/services/service_locator.dart"]
    ROUTE["GoRouter + auth redirect + route pages<br/>lib/shared/routing/app_router.dart<br/>auth_redirect.dart / route_pages.dart"]
    MAIN --> APP
    APP --> DI
    APP --> ROUTE
  end

  subgraph Presentation["Presentation (feature-first)"]
    SHELL["AppShell - nav and connectivity gate<br/>lib/shared/components/app_shell.dart"]
    CUBITS["Cubits - screen state and intents<br/>lib/features/*/presentation/cubit/*.dart"]
    PAGES["Pages - thin BlocBuilder / BlocListener views<br/>lib/features/*/presentation/pages/*.dart"]
    WIDGETS["Focused widgets - one public widget per file<br/>lib/features/*/presentation/widgets/*.dart"]
    SHELL --> PAGES
    PAGES --> CUBITS
    CUBITS --> WIDGETS
  end

  subgraph Domain["Domain (no Flutter, no data imports)"]
    PORTS["Repository interfaces / ports<br/>lib/features/*/domain/repositories/*.dart"]
    ENTITIES["Entities and value objects<br/>lib/core/entities/*.dart<br/>Money in integer minor units"]
    RESULT["Sealed Result + AppError<br/>lib/core/error/result.dart<br/>lib/core/error/app_error.dart"]
    INVOICE["Arabic invoice builder<br/>lib/features/admin/domain/invoice/invoice_pdf_builder.dart"]
    CUBITS --> PORTS
    CUBITS --> ENTITIES
    CUBITS --> RESULT
  end

  subgraph Data["Data adapters"]
    LOCAL["Local persistence<br/>SharedPreferences / flutter_secure_storage<br/>lib/features/*/data/*.dart"]
    REMOTE["Supabase repositories<br/>lib/features/storefront/data/*.dart<br/>lib/features/admin/data/*.dart"]
    PAY["Paymob service and URL guard<br/>lib/features/payments/data/*.dart<br/>lib/features/payments/domain/paymob_url_guard.dart"]
    PORTS --> LOCAL
    PORTS --> REMOTE
    PORTS --> PAY
  end

  subgraph Backend["Supabase backend"]
    AUTH["Supabase Auth"]
    DB["Postgres + RLS + RPC<br/>supabase/migrations/001..085"]
    STORAGE["Storage - product images and avatars"]
    EDGE["Edge Functions<br/>supabase/functions/checkout<br/>paymob-initiate / paymob-callback<br/>instapay-* / order notifications"]
    REMOTE --> AUTH
    REMOTE --> DB
    REMOTE --> STORAGE
    PAY --> EDGE
    EDGE --> DB
  end

  subgraph CrossCut["Cross-cutting services"]
    SENTRY["Sentry crash reporting<br/>lib/shared/services/sentry_crash_reporting_service.dart"]
    PUSH["OneSignal / FCM push<br/>lib/shared/services/push_service.dart"]
    ANALYTICS["Analytics with opt-out<br/>lib/shared/services/analytics_service.dart"]
    ROUTE --> SHELL
    CUBITS --> SENTRY
    CUBITS --> PUSH
    CUBITS --> ANALYTICS
  end

  subgraph Gateway["Gateway seam"]
    FAKES["In-process fakes for tests<br/>integration_test/support/fakes.dart"]
    FAKES -.->|swaps every network adapter| PORTS
  end
```

## Layering rule

`presentation → domain ← data`. No presentation file imports a data adapter;
`test/architecture/presentation_pages_no_data_test.dart` fails the build if one
does (three pre-existing `KNOWN-VIOLATION` entries are documented in
`docs/internal/PHASE6_REPORT.md`). Repositories are constructor-injected and
resolved only in `lib/shared/services/service_locator.dart`.

## Payments

Card checkout is initiated through the `paymob-initiate` Edge Function, rendered
in a guarded WebView (`lib/features/payments/domain/paymob_url_guard.dart`), and
finalised by server-verified `paymob-callback`. InstaPay uses a proof-upload
queue with an admin review screen. Cash on Delivery is confirmed server-side.
All money math is server-authoritative; the client estimate is display-only.

## Local-first behavior

Cart, wishlist, addresses and onboarding state persist locally (`SharedPreferences`;
PII in `flutter_secure_storage`). Catalog, orders, admin operations and checkout
read/write Supabase. Fakes replace every network adapter in integration tests,
so no flow opens a socket.

## Test seams

- Unit/widget: `flutter test` (pixel goldens removed by owner decision).
- Flows: `flutter test integration_test -d <device>` with the fake root above.
- Architecture guardrail: `test/architecture/presentation_pages_no_data_test.dart`.
- SQL proof: owner-run scripts under `supabase/tests/` (never run by the agent).
