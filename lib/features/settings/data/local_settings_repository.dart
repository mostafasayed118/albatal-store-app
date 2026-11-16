import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/error/app_error.dart';
import '../../../core/error/failure_codes.dart';
import '../../../core/error/result.dart';
import '../domain/repositories/settings_repository.dart';

/// Persists preferences as plain strings — no Flutter types here either.
///
/// Stored values are unchanged from before the domain purification
/// (`system`/`light`/`dark`, `en`/`ar`), so existing user preferences
/// remain valid with no migration.
final class LocalSettingsRepository
    implements SettingsRepository, AnalyticsPreferenceRepository {
  LocalSettingsRepository(this._preferences, {String? deviceLanguageCode})
      : _deviceLanguageCode = deviceLanguageCode;

  static const _themeModeKey = 'theme_mode';
  static const _localeKey = 'locale';
  static const _analyticsKey = 'analytics_enabled';

  final SharedPreferences _preferences;

  /// Device language supplied by the composition root; never read from a
  /// Flutter binding here so the settings data layer stays framework-free.
  final String? _deviceLanguageCode;

  @override
  Future<Result<AppSettings>> read() => Result.guard(() async {
        final savedTheme = _preferences.getString(_themeModeKey);
        final savedLanguage = _preferences.getString(_localeKey);
        final themeMode = AppThemeMode.values
                .where((mode) => mode.name == savedTheme)
                .firstOrNull ??
            AppThemeMode.system;
        // A saved choice always wins; only a first run follows the device.
        final locale = savedLanguage == null
            ? AppLocale.fromDeviceLanguage(_deviceLanguageCode)
            : AppLocale.fromLanguageCode(savedLanguage);
        // Missing key = never opted out = ON (OWNER DECISION).
        final analyticsEnabled = _preferences.getBool(_analyticsKey) ?? true;
        return AppSettings(
          themeMode: themeMode,
          locale: locale,
          analyticsEnabled: analyticsEnabled,
        );
      }, 'Unable to read app preferences.', code: kFailureLoad);

  @override
  Future<Result<void>> saveThemeMode(AppThemeMode themeMode) => _write(
        () => _preferences.setString(_themeModeKey, themeMode.name),
      );

  @override
  Future<Result<void>> saveLocale(AppLocale locale) => _write(
        () => _preferences.setString(_localeKey, locale.languageCode),
      );

  @override
  Future<Result<void>> saveAnalyticsEnabled(bool enabled) =>
      _write(() => _preferences.setBool(_analyticsKey, enabled));

  Future<Result<void>> _write(Future<bool> Function() operation) async {
    final result = await Result.guard(
        operation, 'Unable to save app preferences.',
        code: kFailureSave);
    return result.when(
      success: (didPersist) => didPersist
          ? const Success(null)
          : const Failure(
              AppError('Unable to save app preferences.', code: kFailureSave)),
      failure: (error) => Failure(error),
    );
  }
}
