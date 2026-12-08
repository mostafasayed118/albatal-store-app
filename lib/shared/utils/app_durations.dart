/// Named app-wide durations (audit 2026-09-21: inline timing literals
/// that appeared in two features could drift apart silently).
abstract final class AppDurations {
  /// Search-as-you-type debounce shared by the storefront catalog query
  /// and the admin customer directory search.
  static const searchDebounce = Duration(milliseconds: 300);

  /// Fallback poll interval for payment status when realtime events do
  /// not arrive (InstaPay approvals land at arbitrary later times).
  static const paymentPollInterval = Duration(seconds: 45);

  /// Bounded wait for the remote-config refresh on splash; defaults
  /// apply when the endpoint is slow or unreachable.
  static const splashConfigRefreshTimeout = Duration(seconds: 2);
}
