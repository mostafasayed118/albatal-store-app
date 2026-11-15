import 'analytics_service.dart';

/// Records one `screen_view` event per distinct router location.
///
/// The GoRouter delegate notifies on every navigation and refresh; the
/// tracker dedupes consecutive identical paths so a rebuild or a refresh
/// cannot inflate screen-view counts. Lives in the shared service layer so
/// the composition root owns the single hook and no widget scatters
/// analytics calls.
final class AnalyticsScreenTracker {
  AnalyticsScreenTracker(this._analytics);

  final AnalyticsService _analytics;
  String? _lastPath;

  void record(String path) {
    if (path.isEmpty || path == _lastPath) return;
    _lastPath = path;
    _analytics.log(AnalyticsService.screenView, {'screen': path});
  }
}
