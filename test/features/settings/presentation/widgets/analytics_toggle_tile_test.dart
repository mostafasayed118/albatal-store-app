import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/settings/domain/repositories/settings_repository.dart';
import 'package:al_batal_elite/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:al_batal_elite/features/settings/presentation/widgets/settings/analytics_toggle_tile.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo implements SettingsRepository, AnalyticsPreferenceRepository {
  bool? savedAnalytics;

  @override
  Future<Result<AppSettings>> read() async => const Success(AppSettings(
        themeMode: AppThemeMode.system,
        locale: AppLocale.english,
        analyticsEnabled: true,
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
    return const Success(null);
  }
}

void main() {
  testWidgets('the settings toggle reflects and persists the opt-out',
      (tester) async {
    final repo = _Repo();
    final cubit = SettingsCubit(repo);
    addTearDown(cubit.close);
    await cubit.load();

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BlocProvider.value(
        value: cubit,
        child: const Scaffold(body: AnalyticsToggleTile()),
      ),
    ));

    expect(find.text('Share anonymous usage analytics'), findsOneWidget);
    expect(find.textContaining('No personal or order data'), findsOneWidget);

    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isTrue);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(cubit.state.analyticsEnabled, isFalse);
    expect(repo.savedAnalytics, isFalse);
  });
}
