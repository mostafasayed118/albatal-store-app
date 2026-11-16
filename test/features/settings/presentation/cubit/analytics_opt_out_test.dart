import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/settings/domain/repositories/settings_repository.dart';
import 'package:al_batal_elite/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:al_batal_elite/features/settings/presentation/cubit/settings_state.dart';
import 'package:al_batal_elite/shared/services/analytics_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo implements SettingsRepository, AnalyticsPreferenceRepository {
  _Repo({this.analyticsEnabled = true});

  bool analyticsEnabled;
  bool? savedAnalytics;
  Result<void> saveResult = const Success(null);

  @override
  Future<Result<AppSettings>> read() async => Success(AppSettings(
        themeMode: AppThemeMode.system,
        locale: AppLocale.english,
        analyticsEnabled: analyticsEnabled,
      ));

  @override
  Future<Result<void>> saveThemeMode(AppThemeMode themeMode) async =>
      const Success(null);

  @override
  Future<Result<void>> saveLocale(AppLocale locale) async =>
      const Success(null);

  @override
  Future<Result<void>> saveAnalyticsEnabled(bool enabled) async {
    savedAnalytics = enabled;
    if (saveResult is Success) analyticsEnabled = enabled;
    return saveResult;
  }
}

class _PlainRepo implements SettingsRepository {
  @override
  Future<Result<AppSettings>> read() async => const Success(AppSettings(
        themeMode: AppThemeMode.system,
        locale: AppLocale.english,
      ));

  @override
  Future<Result<void>> saveThemeMode(AppThemeMode themeMode) async =>
      const Success(null);

  @override
  Future<Result<void>> saveLocale(AppLocale locale) async =>
      const Success(null);
}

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
  test('a persisted opt-out disables analytics on load', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final cubit = SettingsCubit(
      _Repo(analyticsEnabled: false),
      analytics: analytics,
    );
    addTearDown(analytics.dispose);
    addTearDown(cubit.close);

    await cubit.load();
    expect(cubit.state.analyticsEnabled, isFalse);
    expect(analytics.enabled, isFalse);

    analytics.log(AnalyticsService.productView, {'id': 'p1'});
    await analytics.flush();
    expect(sink.events, isEmpty);
  });

  test('turning analytics off persists and drops buffered events', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final repo = _Repo();
    final cubit = SettingsCubit(repo, analytics: analytics);
    addTearDown(analytics.dispose);
    addTearDown(cubit.close);

    await cubit.load();
    analytics.log(AnalyticsService.productView, {'id': 'buffered'});

    await cubit.toggleAnalytics(false);

    expect(cubit.state.analyticsEnabled, isFalse);
    expect(repo.savedAnalytics, isFalse);
    await analytics.flush();
    expect(sink.events, isEmpty, reason: 'the opt-out clears the buffer');
  });

  test('a repository without the persistence capability still toggles',
      () async {
    final cubit = SettingsCubit(_PlainRepo());
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.toggleAnalytics(false);

    expect(cubit.state.analyticsEnabled, isFalse);
  });

  test('a failed persist reverts the service to the previous choice', () async {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(sink: sink);
    final repo = _Repo()
      ..saveResult = const Failure(AppError('disk full', code: 'save_failed'));
    final cubit = SettingsCubit(repo, analytics: analytics);
    addTearDown(analytics.dispose);
    addTearDown(cubit.close);

    await cubit.load();
    await cubit.toggleAnalytics(false);

    expect(cubit.state.analyticsEnabled, isTrue);
    expect(cubit.state.status, SettingsStatus.failure);

    analytics.log(AnalyticsService.productView, {'id': 'still-on'});
    await analytics.flush();
    expect(sink.events.single.props['id'], 'still-on');
  });
}
