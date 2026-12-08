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
/// `presentation/` except the allowlist below.
///
/// The allowlist is explicit and expected to shrink. Each entry is a
/// pre-existing violation recorded at the time the guard was added, not a
/// blanket exemption.
void main() {
  const allowlist = {
    'lib/features/support/presentation/pages/support_page.dart':
        'KNOWN-VIOLATION: StatelessWidget calls supportRepository.getChannels() '
            'inline; outside MW-4 admin scope, tracked for a later wave.',
  };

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
      if (allowlist.containsKey(normalized)) continue;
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

  test('allowlist entries still exist on disk', () {
    for (final path in allowlist.keys) {
      expect(File(path).existsSync(), isTrue,
          reason: 'stale allowlist entry: $path');
    }
  });
}
