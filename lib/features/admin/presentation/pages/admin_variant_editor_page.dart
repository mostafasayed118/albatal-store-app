import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../shared/components/app_button.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../domain/entities/admin_variant.dart';
import '../../domain/repositories/admin_repository.dart';
import '../cubit/admin_variants_cubit.dart';
import '../widgets/dialog_controllers.dart';

/// Variant editor for a single product — lists variants, add/edit via dialog.
///
/// The cubit consumes the repository's `Result` API via exhaustive switches:
/// no exceptions are caught here and no raw maps are subscripted. The dialog
/// keeps only its local validation and saving spinner.
///
/// The repository is constructor-injected (audit P1); the router resolves
/// it at the composition root. [cubit] can be injected by widget tests.
class AdminVariantEditorPage extends StatefulWidget {
  const AdminVariantEditorPage({
    super.key,
    required this.productId,
    required this.repository,
    this.cubit,
  });
  final String productId;
  final AdminRepository repository;
  final AdminVariantsCubit? cubit;

  @override
  State<AdminVariantEditorPage> createState() => _AdminVariantEditorPageState();
}

class _AdminVariantEditorPageState extends State<AdminVariantEditorPage>
    with DialogControllers {
  late final AdminVariantsCubit _cubit;
  late final bool _ownsCubit;

  @override
  void dispose() {
    disposeDialogControllers();
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _cubit = widget.cubit ??
        AdminVariantsCubit(
          productId: widget.productId,
          repository: widget.repository,
        );
    _ownsCubit = widget.cubit == null;
    _cubit.load();
  }

  Future<void> _showVariantDialog({AdminVariant? existing}) async {
    // Let the tapped row's frame finish rendering before pushing the dialog;
    // a slow device can otherwise starve the route's opening frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final sizeCtrl = newDialogController(existing?.size ?? '');
    final colorCtrl = newDialogController(existing?.color ?? '');
    final stockCtrl = newDialogController(existing?.stock.toString() ?? '');
    final priceCtrl = newDialogController(
      existing?.priceOverride?.format(symbol: '') ?? '',
    );
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null
              ? ctx.l10n.adminAddVariant
              : ctx.l10n.adminEditVariant),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: sizeCtrl,
                  decoration:
                      InputDecoration(labelText: ctx.l10n.adminSizeField),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: colorCtrl,
                  decoration: InputDecoration(labelText: ctx.l10n.color),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: stockCtrl,
                  decoration:
                      InputDecoration(labelText: ctx.l10n.adminStockField),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  decoration: InputDecoration(
                      labelText: ctx.l10n.adminPriceOverrideOptional),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: Text(ctx.l10n.cancel),
            ),
            saving
                ? const Padding(
                    padding: EdgeInsetsDirectional.symmetric(horizontal: 16),
                    child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : AppButton(
                    label: ctx.l10n.save,
                    onPressed: () async {
                      if (sizeCtrl.text.trim().isEmpty ||
                          colorCtrl.text.trim().isEmpty) {
                        showFloatingError(ctx, ctx.l10n.adminSizeColorRequired);
                        return;
                      }
                      final stock = int.tryParse(stockCtrl.text.trim());
                      if (stock == null) {
                        showFloatingError(ctx, ctx.l10n.adminInvalidStock);
                        return;
                      }
                      if (stock < 0) {
                        // The DB enforces this too (001: stock >= 0), but
                        // failing here gives an inline message instead of a
                        // generic save failure.
                        showFloatingError(ctx, ctx.l10n.stockCannotBeNegative);
                        return;
                      }
                      final priceText = priceCtrl.text.trim();
                      final priceOverride = priceText.isEmpty
                          ? null
                          : Money.tryParseMajor(priceText);
                      if (priceText.isNotEmpty && priceOverride == null) {
                        showFloatingError(
                          ctx,
                          priceText.startsWith('-')
                              ? ctx.l10n.adminPriceOverrideNegative
                              : ctx.l10n.adminInvalidPriceOverride,
                        );
                        return;
                      }
                      if (priceOverride != null &&
                          priceOverride.minorUnits <= 0) {
                        // No DB guard existed for price_override until
                        // migration 044 — this is the first line of defense;
                        // the CHECK is the last.
                        showFloatingError(
                            ctx, ctx.l10n.adminPriceOverrideNegative);
                        return;
                      }
                      setDlgState(() => saving = true);
                      final result = await _cubit.saveVariant(
                        size: sizeCtrl.text.trim(),
                        color: colorCtrl.text.trim(),
                        stock: stock,
                        priceOverride: priceOverride,
                      );
                      if (!ctx.mounted) return;
                      result.when(
                        success: (_) {
                          Navigator.pop(ctx);
                          if (!mounted) return;
                          showConfirmation(
                              context, context.l10n.adminVariantSaved);
                        },
                        failure: (error) {
                          // Repository messages are fixed, user-facing
                          // strings — safe to render verbatim.
                          showFloatingError(
                            ctx,
                            failureText(ctx.l10n,
                                code: error.code,
                                message: error.message,
                                fallback: ctx.l10n.errorTitle),
                          );
                          setDlgState(() => saving = false);
                        },
                      );
                    },
                  ),
          ],
        ),
      ),
    );
    // Controllers stay alive on the page State until the page itself is
    // disposed — the dialog's exit animation may still have them mounted.
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider<AdminVariantsCubit>.value(
      value: _cubit,
      child: BlocBuilder<AdminVariantsCubit, AdminVariantsState>(
        builder: (context, state) {
          final body = switch (state.status) {
            AdminVariantsStatus.loading ||
            AdminVariantsStatus.initial =>
              const FeedbackView(type: FeedbackViewType.loading),
            AdminVariantsStatus.error => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        failureText(l10n,
                            code: state.errorCode,
                            message: state.errorMessage,
                            fallback: l10n.errorTitle),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      AppButton(label: l10n.retry, onPressed: _cubit.load),
                    ],
                  ),
                ),
              ),
            AdminVariantsStatus.ready => state.variants.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 48),
                          const SizedBox(height: 12),
                          Text(l10n.adminNoVariants),
                          const SizedBox(height: 12),
                          AppButton(
                              label: l10n.adminAddVariant,
                              onPressed: () => _showVariantDialog()),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _cubit.load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: state.variants.length,
                      itemBuilder: (ctx, i) {
                        final v = state.variants[i];
                        final override = v.priceOverride;
                        return Card(
                          child: ListTile(
                            title: Text('${v.size} / ${v.color}'),
                            subtitle: Text(
                                '${l10n.adminVariantStock(v.stock)}${override != null ? ' • ${l10n.adminVariantOverride(override.format())}' : ''}'),
                            trailing: IconButton(
                              tooltip: l10n.edit,
                              icon: const Icon(Icons.edit),
                              onPressed: () => _showVariantDialog(existing: v),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          };
          return ResponsiveScaffold(
            appBar: AppBar(title: Text(l10n.variants)),
            body: body,
            floatingActionButton: FloatingActionButton(
              onPressed: () => _showVariantDialog(),
              child: const Icon(Icons.add),
            ),
          );
        },
      ),
    );
  }
}
