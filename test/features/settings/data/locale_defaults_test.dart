import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/settings/data/local_settings_repository.dart';
import 'package:al_batal_elite/features/settings/domain/repositories/settings_repository.dart';
import 'package:al_batal_elite/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppSettings> readWith({
  required String? deviceLanguage,
  Map<String, Object> saved = const {},
}) async {
  SharedPreferences.setMockInitialValues(saved);
  final repo = LocalSettingsRepository(
    await SharedPreferences.getInstance(),
    deviceLanguageCode: deviceLanguage,
  );
  return (await repo.read() as Success<AppSettings>).value;
}

void main() {
  test('device Arabic with no saved preference selects Arabic', () async {
    expect((await readWith(deviceLanguage: 'ar')).locale, AppLocale.arabic);
  });

  test('device English with no saved preference selects English', () async {
    expect((await readWith(deviceLanguage: 'en')).locale, AppLocale.english);
  });

  test('an unsupported device locale falls back to English', () async {
    expect((await readWith(deviceLanguage: 'fr')).locale, AppLocale.english);
    expect((await readWith(deviceLanguage: null)).locale, AppLocale.english);
  });

  test('a saved preference overrides the device locale', () async {
    expect(
      (await readWith(deviceLanguage: 'ar', saved: {'locale': 'en'})).locale,
      AppLocale.english,
    );
    expect(
      (await readWith(deviceLanguage: 'en', saved: {'locale': 'ar'})).locale,
      AppLocale.arabic,
    );
  });

  test('the first-run choice survives a restart with a different device',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = LocalSettingsRepository(prefs, deviceLanguageCode: 'ar');
    await first.saveLocale(AppLocale.english);

    final restarted = LocalSettingsRepository(prefs, deviceLanguageCode: 'ar');
    final settings = (await restarted.read() as Success<AppSettings>).value;
    expect(settings.locale, AppLocale.english);
  });

  test('SettingsCubit exposes the device Arabic default as Locale(ar)',
      () async {
    SharedPreferences.setMockInitialValues({});
    final cubit = SettingsCubit(LocalSettingsRepository(
      await SharedPreferences.getInstance(),
      deviceLanguageCode: 'ar',
    ));
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.locale, const Locale('ar'));
  });
}
