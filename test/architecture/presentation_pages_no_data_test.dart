import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guardrail for MW-4: presentation pages must not import data-layer code,
/// service-locate, or call a repository directly. Data access belongs in a
/// cubit; pages only receive cubits/repositories via their constructors at
/// the composition root.
///
/// The allowlist is explicit and expected to shrink. Each entry is a
/// pre-existing violation recorded at the time the guard was added, not a
/// blanket exemption.
void main() {
  const allowlist = {
    'lib/features/admin/presentation/pages/admin_catalog_page.dart':
        'KNOWN-VIOLATION: guarded navigation calls repository.isCurrentUserAdmin() '
            '(read-only access check, no CRUD state); pre-existing MW-4 item.',
    'lib/features/admin/presentation/pages/admin_image_upload_flow.dart':
        'KNOWN-VIOLATION: pure context-free upload helper calls '
            'repository.adminSetProductImages; it is invoked by AdminImagesCubit, '
            'not a widget State. Expected to shrink when the helper moves to data.',
    'lib/features/support/presentation/pages/support_page.dart':
        'KNOWN-VIOLATION: StatelessWidget calls supportRepository.getChannels() '
            'inline; outside MW-4 admin scope, tracked for a later wave.',
  };

  final dataImport = RegExp(r'import\s+.+/data/');
  final repositoryCall = RegExp(r'\b\w*[Rr]epository\w*\s*\.\s*\w+\s*\(');
  final serviceLocator = RegExp(r'\bgetIt\s*<');

  test(
      'no presentation page imports data, service-locates or calls a repository',
      () {
    final root = Directory('lib/features');
    expect(root.existsSync(), isTrue, reason: 'run from the repository root');

    final pages = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) =>
            f.path.replaceAll(r'\', '/').contains('/presentation/pages/'))
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(pages, isNotEmpty, reason: 'guard must actually scan pages');

    final violations = <String>[];
    for (final page in pages) {
      final normalized = page.path.replaceAll(r'\', '/');
      if (allowlist.containsKey(normalized)) continue;
      final source = page.readAsStringSync();
      if (dataImport.hasMatch(source)) {
        violations.add('$normalized imports from /data/');
      }
      if (serviceLocator.hasMatch(source)) {
        violations.add('$normalized uses getIt<>');
      }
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
