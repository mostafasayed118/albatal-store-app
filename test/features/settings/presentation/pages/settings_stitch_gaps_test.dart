import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/settings/domain/account_deletion_port.dart';
import 'package:al_batal_elite/features/settings/domain/repositories/settings_repository.dart';
import 'package:al_batal_elite/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:al_batal_elite/features/settings/presentation/pages/settings_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/shared/services/biometric_service.dart';
import 'package:al_batal_elite/shared/services/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Repo implements SettingsRepository {
  final savedThemes = <AppThemeMode>[];
  final savedLocales = <AppLocale>[];

  @override
  Future<Result<AppSettings>> read() async => const Success(
      AppSettings(themeMode: AppThemeMode.system, locale: AppLocale.english));

  @override
  Future<Result<void>> saveThemeMode(AppThemeMode themeMode) async {
    savedThemes.add(themeMode);
    return const Success(null);
  }

  @override
  Future<Result<void>> saveLocale(AppLocale locale) async {
    savedLocales.add(locale);
    return const Success(null);
  }
}

final class _Prefs implements NotificationPrefsStore {
  @override
  bool get orderNotificationsEnabled => true;

  @override
  bool get pushEnabled => false;

  @override
  void setOrderNotifications(bool enabled) {}

  @override
  void setPush(bool enabled) {}
}

final class _Lock implements AppLockPrefsStore {
  bool _enabled = false;

  @override
  bool get enabled => _enabled;

  @override
  void setEnabled(bool value) => _enabled = value;
}

final class _Notifications implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _Biometrics implements BiometricService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _GuestDeletion implements AccountDeletionPort {
  @override
  bool get isAuthenticated => false;

  @override
  Future<Result<void>> deleteAccount({required String email}) async =>
      const Success(null);

  @override
  void clearGuestData() {}
}

void main() {
  late _Repo repo;
  late SettingsCubit cubit;

  setUp(() async {
    repo = _Repo();
    cubit = SettingsCubit(
      repo,
      notificationPrefs: _Prefs(),
      notifications: _Notifications(),
      biometrics: _Biometrics(),
      appLockStore: _Lock(),
    );
    await cubit.load();
  });

  tearDown(() => cubit.close());

  Widget harness() => BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsPage(accountDeletion: _GuestDeletion()),
        ),
      );

  testWidgets('three groups render with their settings inside', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('Preferences'), findsOneWidget);
    expect(find.text('Security & Alerts'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Biometric Lock'), findsOneWidget);
    expect(find.text('Customer Support'), findsOneWidget);
  });

  testWidgets('theme segmented control changes the theme', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settingsThemeSegments')), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(cubit.state.themeMode, ThemeMode.light);
    expect(repo.savedThemes.last, AppThemeMode.light);
  });

  testWidgets('language segmented control changes the language',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('settingsLanguageSegments')), findsOneWidget);
    await tester.tap(find.text('Arabic'));
    await tester.pumpAndSettle();

    expect(cubit.state.locale, const Locale('ar'));
    expect(repo.savedLocales.last, AppLocale.arabic);
  });

  testWidgets('version footer shows the real app version, not the frame',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('Version 1.0.0 (1)'), findsOneWidget);
    expect(find.textContaining('2.4.1'), findsNothing);
    expect(find.textContaining('Build 824'), findsNothing);
  });

  test('Arabic settings copy resolves', () {
    final ar = AppLocalizationsAr();
    expect(ar.settingsPreferences, 'التفضيلات');
    expect(ar.settingsSecurityAlerts, 'الأمان والتنبيهات');
    expect(ar.settingsAccount, 'الحساب');
    expect(ar.biometricLockLabel, 'القفل الحيوي');
    expect(ar.notificationsLabel, 'الإشعارات');
    expect(ar.settingsVersion('1.0.0 (1)'), contains('1.0.0'));
  });
}
