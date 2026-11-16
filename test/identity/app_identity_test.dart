import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('app name and version are consistent across platforms', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.0+1'));

    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="Al Batal Elite"'));
    expect(manifest, isNot(contains('android:label="albatal_store"')));

    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<string>Al Batal Elite</string>'));
    expect(plist, isNot(contains('Albatal Store')));

    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains("title: 'Al Batal Elite'"));

    final changelog = File('CHANGELOG.md').readAsStringSync();
    expect(changelog, contains('## [1.0.0]'));
  });

  test('empty helper directory is removed and plugin deps stay ignored', () {
    expect(Directory('lib/core/helper').existsSync(), isFalse);
    expect(File('.gitignore').readAsStringSync(),
        contains('.flutter-plugins-dependencies'));
  });
}
