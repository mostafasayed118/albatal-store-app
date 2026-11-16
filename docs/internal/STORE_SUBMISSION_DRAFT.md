# Store submission draft — Al Batal Elite 1.0.0 (DRAFT ONLY)

**Status: DRAFT.** Nothing here has been published, submitted, or sent to any
store. Every uncertain answer is marked `UNKNOWN — OWNER DECISION`. Facts are
derived only from the tracked repository and prior phase reports.

## Privacy policy

- Privacy policy URL: `UNKNOWN — OWNER DECISION` (placeholder:
  `https://<OWNER-DOMAIN>/privacy`).
- In-app privacy policy screen: `lib/features/support/presentation/pages/privacy_policy_page.dart`
  renders the policy copy; the deployed URL is an owner setting.
- **Sentry crash-reporting note (required one sentence):** "The app uses Sentry
  to collect crash and error diagnostics; there is no user-facing toggle for
  this reporting." This states plainly that no toggle exists.

## Data Safety (Google Play) — derived from declared permissions and bundled SDKs

Permissions declared in `android/app/src/main/AndroidManifest.xml`:
`INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS`, `VIBRATE`,
`USE_BIOMETRIC`.

| Data Safety question | Draft answer | Basis |
|---|---|---|
| Data collected | Email address, name, phone number, delivery addresses, order history, device identifier for notifications | `ios/Runner/PrivacyInfo.xcprivacy` collected-data types; profile/address/order entities |
| Is data encrypted in transit? | Yes — HTTPS to Supabase/Edge Functions | `INTERNET` permission + Supabase client config |
| Is data processed ephemerally or persisted? | Both: local encrypted session/PII (`flutter_secure_storage`) and server-side Supabase | `lib/shared/services/secure_store.dart`, `supabase/` schema |
| Purpose | App functionality only (no tracking, no advertising) | iOS manifest purpose `AppFunctionality`, `Tracking=false` |
| Data shared with third parties | Supabase (backend/auth/database), Paymob (card payments), OneSignal/FCM (push), Sentry (crash diagnostics) | Bundled SDKs and documented data flows |
| Biometrics | Optional app lock, on-device; no biometric data leaves the device | `USE_BIOMETRIC`, `lib/shared/services/biometric_service.dart` |
| Notifications | Order-status push and local reminders; user can opt out in settings | `POST_NOTIFICATIONS`, notification service |
| Analytics | Funnel events with persisted opt-out (default ON) | `lib/shared/services/analytics_service.dart`, `docs/internal/PHASE3_REPORT.md` |
| Children's data / audience | `UNKNOWN — OWNER DECISION` | No target-audience declaration found |
| Data deletion mechanism | Account deletion flow exists; server RPC + local wipe | `lib/features/settings/` delete-account flow |
| Retention periods | `UNKNOWN — OWNER DECISION` | No retention policy documented in repo |
| Whether answers match the live privacy policy | `UNKNOWN — OWNER DECISION` | Policy URL not set |

## Third-party SDK inventory (from pubspec / platform config)

| SDK | Role | Data implication |
|---|---|---|
| Supabase (`supabase_flutter`) | Auth, database, storage, Edge Functions | Account/profile/order/catalog data |
| Paymob (via Edge Functions + WebView) | Card payment initiation/callback | Payment identifiers and transaction references; card PAN is handled by Paymob, not stored locally (server-side orchestration) |
| Sentry (`sentry_flutter`) | Crash/error reporting | Diagnostic events; no toggle (see sentence above) |
| OneSignal / FCM (`onesignal_flutter`, firebase messaging) | Push delivery | Push subscription identifier |
| `flutter_secure_storage` | Local encrypted session/PII | On-device only |

## Owner decisions required before submission

1. Set the privacy-policy URL and confirm the in-app copy matches it.
2. Confirm data-retention periods and children's-audience classification.
3. Confirm whether the staging/production identifiers in `config/` should be
   build-time variables before public release (Phase 7 raised this).
4. Confirm the Sentry disclosure sentence is acceptable in the final policy.
5. Confirm store account, signing, and release-track details (all outside this
   repository).
