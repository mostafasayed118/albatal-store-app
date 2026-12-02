/// App version shown in the Settings footer.
///
/// The source of truth is `pubspec.yaml` (`version: 1.0.0+1`). This mirror is
/// pinned by `test/features/settings/presentation/app_version_pubspec_test.dart`
/// so a pubspec bump that forgets the footer fails the suite instead of
/// shipping a stale number. Never copy a design-frame version here.
abstract final class AppVersion {
  static const name = '1.0.0';
  static const build = 1;

  static String get display => '$name ($build)';
}
