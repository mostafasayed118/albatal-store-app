import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guardrail for MW-4: presentation pages and widgets must not import
/// data-layer code, service-locate, or call a repository directly. Data
/// access belongs in a cubit; pages and widgets only receive
/// cubits/repositories via their constructors at the composition root.
///
/// Cubits under `presentation/cubit/` are exempt from the
/// repository-call rule: calling a repository port is their job. The
/// data-import and service-locator rules still apply everywhere under
/// `presentation/`.
///
/// History: the support page was the last allowlisted entry (it called
/// `supportRepository.getChannels()` synchronously in build). P2-23
/// moved that read into a SupportCubit, so the allowlist is gone; any
/// new violation must be fixed, not exempted.
void main() {
  final dataImport = RegExp(r"""(?:import|export)\s+['"][^'"]*/data/""");
  final supabaseImport =
      RegExp(r"""(?:import|export)\s+['"]package:supabase_flutter/""");
  final repositoryCall = RegExp(r'\b\w*[Rr]epository\w*\s*\.\s*\w+\s*\(');
  final serviceLocator = RegExp(r'\bgetIt\s*(<|\.)|\bGetIt\.instance\b');

  test(
      'no presentation page or widget imports data, service-locates or '
      'calls a repository', () {
    final root = Directory('lib/features');
    expect(root.existsSync(), isTrue, reason: 'run from the repository root');

    final files = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.replaceAll(r'\', '/').contains('/presentation/'))
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, isNotEmpty, reason: 'guard must actually scan presentation');

    final violations = <String>[];
    for (final file in files) {
      final normalized = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      if (dataImport.hasMatch(source)) {
        violations.add('$normalized imports from /data/');
      }
      if (supabaseImport.hasMatch(source)) {
        violations.add('$normalized imports supabase_flutter');
      }
      if (serviceLocator.hasMatch(source)) {
        violations.add('$normalized uses getIt<>');
      }
      // Cubits legitimately call repository ports; widgets must not.
      if (normalized.contains('/presentation/cubit/')) continue;
      final calls = repositoryCall.allMatches(source).map((m) => m.group(0));
      for (final call in calls) {
        violations.add('$normalized calls $call');
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'presentation/data layering regression:\n${violations.join('\n')}',
    );
  });
}
