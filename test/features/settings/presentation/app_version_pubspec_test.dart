import 'dart:io';

import 'package:al_batal_elite/features/settings/presentation/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppVersion mirrors the pubspec version and build number', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*(\S+)\+(\d+)\s*$', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec version must be name+build');
    expect(AppVersion.name, match!.group(1));
    expect(AppVersion.build, int.parse(match.group(2)!));
    expect(AppVersion.display, '${match.group(1)} (${match.group(2)})');
  });
}
