import 'package:flutter/foundation.dart';

/// Environment configuration for dev/staging/production.
///
/// SECURITY MODEL
/// --------------
/// Configuration is injected at **build time** via
/// `--dart-define-from-file=config/<env>.json`. Values are baked into the
/// compiled artifact by the Dart compiler; nothing is read from disk or an
/// asset bundle at runtime.
///
/// ALLOWED client-side values (public, safe to ship):
///   - SUPABASE_URL
///   - SUPABASE_ANON_KEY
///   - SENTRY_DSN  (only when Sentry is approved and added to pubspec)
///
/// NEVER shipped to the Flutter client (server-only secrets):
///   - PAYMOB_API_KEY
///   - PAYMOB_INTEGRATION_ID
///   - PAYMOB_HMAC_SECRET
///   - PAYMOB_IFRAME_ID
///   - SUPABASE_SERVICE_ROLE_KEY
///   - SCHEDULER_SECRET
///   - any Edge Function secret
///
/// Those server secrets live ONLY in Supabase Edge Function environment
/// variables / the Supabase dashboard and are never referenced from Dart.
class EnvConfig {
  const EnvConfig._();

  /// Public Supabase project URL. Safe to ship (anon access is enforced by RLS).
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Public anon key. Safe to ship — RLS is the trust boundary, not the key.
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Sentry DSN. Public identifier; only set when Sentry is approved.
  static const String sentryDsn = String.fromEnvironment('SENTRY_DSN');

  /// Public web origin used to build shareable product links
  /// (feature-batch §5). Compile-time const; the same host parses
  /// inbound deep links back into the app (DeepLinkParser).
  ///
  /// REQUIRED at build time (P1-17): there is deliberately NO
  /// production default — the owner does not own the previously
  /// hardcoded domain, and a silent fallback would point share links
  /// and auth redirects at a stranger's origin. A build that forgets
  /// `--dart-define=WEB_BASE_URL=...` gets an empty string here and
  /// fails [validate] loudly instead of shipping wrong links.
  static const String webBaseUrl = String.fromEnvironment('WEB_BASE_URL');

  /// Redirect target for password-recovery emails. Web builds land on the
  /// `/reset-password` page (the fragment carries the recovery tokens);
  /// native builds use the custom-scheme fallback parsed by the deep-link
  /// parser.
  static String get passwordRecoveryRedirect {
    final base = Uri.tryParse(webBaseUrl);
    if (kIsWeb && base != null) {
      return base
          .replace(path: '/reset-password', query: null, fragment: null)
          .toString();
    }
    return 'albatal://reset-password';
  }

  /// Redirect target for the OAuth browser round-trip. Web builds land on
  /// the `/login-callback` page; native builds use the custom-scheme
  /// fallback parsed by the deep-link parser.
  static String get oauthRedirect {
    final base = Uri.tryParse(webBaseUrl);
    if (kIsWeb && base != null) {
      return base
          .replace(path: '/login-callback', query: null, fragment: null)
          .toString();
    }
    return 'albatal://login-callback';
  }

  /// OneSignal app id (feature-batch §12). Empty = push disabled; the
  /// PushService scaffold no-ops so builds without push config work.
  static const String onesignalAppId =
      String.fromEnvironment('ONESIGNAL_APP_ID');

  /// Current environment name. Set via `--dart-define=APP_ENV=staging`
  /// (or in `config/env.*.json` via `--dart-define-from-file`); falls back
  /// to `development` in debug builds and `production` otherwise.
  static String get environment {
    const defined = String.fromEnvironment('APP_ENV');
    if (defined.isNotEmpty) return defined;
    return kDebugMode ? 'development' : 'production';
  }

  /// Validate that all required client env vars are present.
  ///
  /// Returns a list of missing variable names. An empty list means the
  /// build was configured correctly via `--dart-define-from-file`.
  static List<String> validate() {
    final missing = <String>[];
    if (supabaseUrl.isEmpty) missing.add('SUPABASE_URL');
    if (supabaseAnonKey.isEmpty) missing.add('SUPABASE_ANON_KEY');
    if (webBaseUrl.isEmpty) missing.add('WEB_BASE_URL');
    return missing;
  }
}
