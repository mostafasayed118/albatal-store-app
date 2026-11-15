import 'package:al_batal_elite/shared/services/analytics_screen_tracker.dart';
import 'package:al_batal_elite/shared/services/analytics_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingSink implements AnalyticsSink {
  final events = <({String name, Map<String, dynamic> props})>[];

  @override
  Future<void> send(String name, Map<String, dynamic> props) async {
    events.add((name: name, props: props));
  }

  @override
  Future<void> sendBatch(
      List<({String name, Map<String, dynamic> props})> batch) async {
    events.addAll(batch);
  }
}

void main() {
  test('records one screen_view per distinct route', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final tracker = AnalyticsScreenTracker(analytics);

    tracker.record('/catalog');
    tracker.record('/catalog');
    tracker.record('/product/123');
    await analytics.flush();

    expect(sink.events, hasLength(2));
    expect(sink.events.first.name, AnalyticsService.screenView);
    expect(sink.events.first.props, {'screen': '/catalog'});
    expect(sink.events.last.props, {'screen': '/product/123'});
  });

  test('does not record an empty route', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final tracker = AnalyticsScreenTracker(analytics);

    tracker.record('');
    await analytics.flush();

    expect(sink.events, isEmpty);
  });
}
