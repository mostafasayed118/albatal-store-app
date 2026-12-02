import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/components/adaptive_sheet.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/services/share_service.dart';
import '../../domain/categories_csv_exporter.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_repository.dart';
import '../cubit/admin_categories_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dashboard/admin_category_chip.dart';

/// Catalog category management — the hub's "Categories" destination.
///
/// Deliberately read-only: the backend exposes no category write RPC yet
/// (migration 033 added product/variant/image writes only), so pretending
/// otherwise would mean UI that cannot save. This page still earns its
/// place as the hub destination: it shows the real categories with ids
/// (which the product form's category dropdown consumes) and flags
/// inactive ones.
///
/// The repository is constructor-injected (audit P1); the router resolves
/// it at the composition root. [cubit] can be injected by widget tests.
class AdminCategoriesPage extends StatefulWidget {
  const AdminCategoriesPage({
    super.key,
    required this.repository,
    this.cubit,
    this.shareService,
  });

  final AdminRepository repository;
  final AdminCategoriesCubit? cubit;

  /// CSV share sink; the router always injects it, page tests may omit it.
  final ShareService? shareService;

  @override
  State<AdminCategoriesPage> createState() => _AdminCategoriesPageState();
}

class _AdminCategoriesPageState extends State<AdminCategoriesPage> {
  late final AdminCategoriesCubit _cubit;
  late final bool _ownsCubit;

  @override
  void initState() {
    super.initState();
    _cubit =
        widget.cubit ?? AdminCategoriesCubit(repository: widget.repository);
    _ownsCubit = widget.cubit == null;
    _cubit.load();
  }

  @override
  void dispose() {
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  Future<void> _exportCsv(List<AdminCategory> categories) async {
    final service = widget.shareService;
    if (service == null) return;
    await service.shareFile(
      fileName: categoriesCsvFileName(DateTime.now()),
      content: buildCategoriesCsv(categories),
      mimeType: 'text/csv',
    );
  }

  /// Add ([category] == null) or edit one category. The write goes through
  /// the cubit; the snackbar reflects what the repository actually did.
  Future<void> _showCategorySheet(
    BuildContext context, {
    AdminCategory? category,
  }) async {
    // Plain locals + TextFormField(initialValue) instead of controllers:
    // the sheet route's exit animation still rebuilds these fields after
    // `showModalBottomSheet` returns, and disposing a controller there
    // trips "used after dispose" (the trap the wholesale sheet documents).
    var name = category?.name ?? '';
    var slug = category?.slug ?? '';
    var sortText = '${category?.sortOrder ?? 0}';
    var active = category?.isActive ?? true;
    final cubit = context.read<AdminCategoriesCubit>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => AdaptiveSheet(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  category == null
                      ? sheetContext.l10n.adminAddCategory
                      : sheetContext.l10n.adminEditCategory,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('adminCategoryName'),
                  initialValue: name,
                  onChanged: (value) => name = value,
                  decoration: InputDecoration(
                      labelText: sheetContext.l10n.adminCategoryName),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('adminCategorySlug'),
                  initialValue: slug,
                  onChanged: (value) => slug = value,
                  decoration: InputDecoration(
                    labelText: sheetContext.l10n.adminCategorySlug,
                    hintText: sheetContext.l10n.adminCategorySlugHint,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('adminCategorySortOrder'),
                  initialValue: sortText,
                  onChanged: (value) => sortText = value,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: sheetContext.l10n.adminCategorySortOrder),
                ),
                if (category != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(sheetContext.l10n.adminPublished),
                    value: active,
                    onChanged: (value) => setSheetState(() => active = value),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('adminCategorySave'),
                  onPressed: () {
                    final trimmed = name.trim();
                    if (trimmed.isEmpty) return;
                    final sort = int.tryParse(sortText.trim()) ?? 0;
                    Navigator.of(sheetContext).pop();
                    _saveCategory(
                      cubit: cubit,
                      category: category,
                      name: trimmed,
                      slug: slug.trim(),
                      sortOrder: sort,
                      isActive: active,
                    );
                  },
                  child: Text(sheetContext.l10n.save),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveCategory({
    required AdminCategoriesCubit cubit,
    required AdminCategory? category,
    required String name,
    required String slug,
    required int sortOrder,
    required bool isActive,
  }) async {
    final l10n = context.l10n;
    final bool ok;
    if (category == null) {
      ok = await cubit.createCategory(
        name: name,
        slug: slug.isEmpty ? null : slug,
        sortOrder: sortOrder,
      );
    } else {
      ok = await cubit.updateCategory(
        id: category.id,
        name: name,
        slug: slug.isEmpty ? category.slug : slug,
        isActive: isActive,
        sortOrder: sortOrder,
      );
    }
    if (!mounted) return;
    if (ok) {
      showConfirmation(context, l10n.adminCategorySaved);
      return;
    }
    final state = cubit.state;
    showFloatingError(
      context,
      failureText(
        l10n,
        code: state.saveErrorCode,
        message: state.saveError,
        fallback: l10n.adminFailureCategorySave,
      ),
    );
    cubit.clearSaveError();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider<AdminCategoriesCubit>.value(
      value: _cubit,
      child: BlocBuilder<AdminCategoriesCubit, AdminCategoriesState>(
        builder: (context, state) {
          final body = switch (state.status) {
            AdminCategoriesStatus.loading ||
            AdminCategoriesStatus.initial =>
              const FeedbackView(type: FeedbackViewType.loading),
            AdminCategoriesStatus.error => AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                onRetry: _cubit.load,
              ),
            AdminCategoriesStatus.ready => state.categories.isEmpty
                ? FeedbackView(
                    type: FeedbackViewType.empty,
                    title: l10n.adminNoCategories,
                    body: l10n.adminNoCategoriesBody,
                  )
                : RefreshIndicator(
                    onRefresh: _cubit.load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: state.categories.length,
                      itemBuilder: (ctx, i) {
                        final c = state.categories[i];
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              Icons.category_outlined,
                              color: c.isActive
                                  ? null
                                  : Theme.of(context).colorScheme.outline,
                            ),
                            title: Text(c.name),
                            subtitle: Text(c.slug.isNotEmpty ? c.slug : c.id),
                            trailing: AdminCategoryChip(isActive: c.isActive),
                            onTap: () =>
                                _showCategorySheet(context, category: c),
                          ),
                        );
                      },
                    ),
                  ),
          };
          return ResponsiveScaffold(
            appBar: AppBar(
              title: Text(l10n.categories),
              actions: [
                if (widget.shareService != null)
                  IconButton(
                    tooltip: l10n.exportCategoriesCsv,
                    onPressed: state.categories.isEmpty
                        ? null
                        : () => _exportCsv(state.categories),
                    icon: const Icon(Icons.share_outlined),
                  ),
              ],
            ),
            body: body,
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _showCategorySheet(context),
              icon: const Icon(Icons.add),
              label: Text(l10n.adminAddCategory),
            ),
          );
        },
      ),
    );
  }
}
