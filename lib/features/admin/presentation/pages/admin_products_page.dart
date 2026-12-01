import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/share_service.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/products_csv_exporter.dart';
import '../../domain/repositories/admin_repository.dart';
import '../cubit/admin_products_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/catalog/admin_product_filter_bar.dart';
import '../widgets/dashboard/admin_kpi_strip.dart';

/// Catalog product management — the hub's "Products" destination.
///
/// Serves two duties by design:
///  1. the manage surface (list every product — including inactive ones —
///     create new, edit, and jump into per-product variant/image editing);
///  2. the product picker the hub's Variants and Images tiles land on
///     (both editors require a product id, which only a list can supply).
///
/// Create is reached via `/admin/products/new` (a route, not a dialog) so
/// a deep link or a future shortcut can open the form directly; editing
/// uses `/admin/products/:id`.
///
/// The repository is constructor-injected (audit P1); the router resolves
/// it at the composition root. [cubit] can be injected by widget tests.
class AdminProductsPage extends StatefulWidget {
  const AdminProductsPage({
    super.key,
    required this.repository,
    this.cubit,
    this.shareService,
  });

  final AdminRepository repository;
  final AdminProductsCubit? cubit;

  /// CSV share sink. Optional so page tests that do not exercise the export
  /// keep their existing harness; the router always injects it.
  final ShareService? shareService;

  @override
  State<AdminProductsPage> createState() => _AdminProductsPageState();
}

class _AdminProductsPageState extends State<AdminProductsPage> {
  late final AdminProductsCubit _cubit;
  late final bool _ownsCubit;

  @override
  void initState() {
    super.initState();
    _cubit = widget.cubit ?? AdminProductsCubit(repository: widget.repository);
    _ownsCubit = widget.cubit == null;
    _cubit.load();
  }

  @override
  void dispose() {
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  /// Product edit is the only flow that returns a "changed" signal
  /// (`context.pop(true)` after a successful save) — refresh so the
  /// list never shows a stale name, price, or active flag.
  Future<void> _editProduct(AdminProduct product) async {
    final changed = await context.push<bool>(Routes.adminProduct(product.id));
    if (!context.mounted) return;
    if (changed == true) await _cubit.load();
  }

  Future<void> _newProduct() async {
    final changed = await context.push<bool>(Routes.adminProductNew);
    if (!context.mounted) return;
    if (changed == true) await _cubit.load();
  }

  /// Exports exactly the rows the filters leave visible — the same
  /// "export what you see" contract as the order queue.
  Future<void> _exportCsv(List<AdminProduct> products) async {
    final service = widget.shareService;
    if (service == null) return;
    await service.shareFile(
      fileName: productsCsvFileName(DateTime.now()),
      content: buildProductsCsv(products),
      mimeType: 'text/csv',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider<AdminProductsCubit>.value(
      value: _cubit,
      child: BlocBuilder<AdminProductsCubit, AdminProductsState>(
        builder: (context, state) {
          final body = switch (state.status) {
            AdminProductsStatus.loading ||
            AdminProductsStatus.initial =>
              const FeedbackView(type: FeedbackViewType.loading),
            AdminProductsStatus.error => AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                onRetry: _cubit.load,
              ),
            AdminProductsStatus.ready => state.products.isEmpty
                ? FeedbackView(
                    type: FeedbackViewType.empty,
                    title: l10n.adminNoProducts,
                    body: l10n.adminNoProductsBody,
                    actionLabel: l10n.adminNewProduct,
                    onAction: _newProduct,
                  )
                : Column(
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth < 700) {
                            return const SizedBox.shrink();
                          }
                          final active =
                              state.products.where((p) => p.isActive).length;
                          final scheme = Theme.of(context).colorScheme;
                          return Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                                16, 12, 16, 0),
                            child: AdminKpiStrip(items: [
                              AdminKpi(
                                label: l10n.products,
                                value: '${state.products.length}',
                                icon: Icons.checkroom,
                                color: scheme.primary,
                              ),
                              AdminKpi(
                                label: l10n.adminPublished,
                                value: '$active',
                                icon: Icons.visibility_outlined,
                                color: scheme.secondary,
                              ),
                              AdminKpi(
                                label: l10n.adminDraft,
                                value: '${state.products.length - active}',
                                icon: Icons.edit_note,
                                color: scheme.tertiary,
                              ),
                            ]),
                          );
                        },
                      ),
                      AdminProductFilterBar(state: state),
                      const SizedBox(height: 4),
                      Expanded(
                        child: state.visibleProducts.isEmpty
                            ? FeedbackView(
                                type: FeedbackViewType.empty,
                                icon: Icons.search_off,
                                title: l10n.noResultsFound,
                              )
                            : RefreshIndicator(
                                onRefresh: _cubit.load,
                                child: ListView.builder(
                                  padding: const EdgeInsets.only(bottom: 88),
                                  itemCount: state.visibleProducts.length,
                                  itemBuilder: (ctx, i) {
                                    final p = state.visibleProducts[i];
                                    final category = p.categoryName.isNotEmpty
                                        ? p.categoryName
                                        : '—';
                                    // Inactive rows say so in words — the
                                    // dimmed icon alone reads as a rendering
                                    // glitch.
                                    final subtitle = p.isActive
                                        ? '$category • ${p.slug}'
                                        : '$category • ${p.slug} • ${l10n.inactive}';
                                    return Card(
                                      child: ListTile(
                                        leading: Icon(
                                          p.isActive
                                              ? Icons.shopping_bag_outlined
                                              : Icons.shopping_bag,
                                          color: p.isActive
                                              ? null
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .outline,
                                        ),
                                        title: Text(p.name),
                                        subtitle: Text(subtitle),
                                        // Row opens variant management (the
                                        // most frequent per-product task); the
                                        // trailing icons cover gallery and the
                                        // edit form.
                                        onTap: () => context
                                            .push(Routes.adminVariant(p.id)),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: l10n.adminImagesTooltip,
                                              icon: const Icon(
                                                  Icons.image_outlined),
                                              onPressed: () => context.push(
                                                  Routes.adminImage(p.id)),
                                            ),
                                            IconButton(
                                              tooltip: l10n.adminEditProduct,
                                              icon: const Icon(
                                                  Icons.edit_outlined),
                                              onPressed: () => _editProduct(p),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ],
                  ),
          };
          return ResponsiveScaffold(
            appBar: AppBar(
              title: Text(l10n.products),
              actions: [
                if (widget.shareService != null)
                  IconButton(
                    tooltip: l10n.exportProductsCsv,
                    onPressed: state.visibleProducts.isEmpty
                        ? null
                        : () => _exportCsv(state.visibleProducts),
                    icon: const Icon(Icons.share_outlined),
                  ),
              ],
            ),
            body: body,
            floatingActionButton: FloatingActionButton.extended(
              onPressed: _newProduct,
              icon: const Icon(Icons.add),
              label: Text(l10n.adminNewProduct),
            ),
          );
        },
      ),
    );
  }
}
