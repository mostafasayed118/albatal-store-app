import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_categories_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/services/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

class _RecordingShareService implements ShareService {
  final List<({String fileName, String content, String mimeType})> files = [];

  @override
  Future<void> shareText(String message) async {}

  @override
  Future<void> shareFile({
    required String fileName,
    required String content,
    required String mimeType,
  }) async =>
      files.add((fileName: fileName, content: content, mimeType: mimeType));
}

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  testWidgets('exports the categories list as CSV', (tester) async {
    when(() => repo.getAllCategories()).thenAnswer((_) async => const Success([
          AdminCategory(id: 'c1', name: 'Silk', isActive: true),
          AdminCategory(id: 'c2', name: 'Velvet', isActive: false),
        ]));
    final share = _RecordingShareService();

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AdminCategoriesPage(repository: repo, shareService: share),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Export categories as CSV'));
    await tester.pump();

    expect(share.files, hasLength(1));
    final file = share.files.single;
    expect(file.mimeType, 'text/csv');
    expect(file.fileName, startsWith('categories-'));
    expect(file.content, contains('category_id,name,active'));
    expect(file.content, contains('c1,Silk,true'));
    expect(file.content, contains('c2,Velvet,false'));
  });
}
