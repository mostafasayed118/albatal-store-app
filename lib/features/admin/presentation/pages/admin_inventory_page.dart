import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../domain/entities/low_stock_variant.dart';
import '../cubit/admin_low_stock_cubit.dart';
import '../cubit/admin_status.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dashboard/admin_stock_tile.dart';
import '../widgets/dialog_controllers.dart';

/// Admin inventory — low stock alerts, stock editing.
class AdminInventoryPage extends StatefulWidget {
  const AdminInventoryPage({super.key});

  @override
  State<AdminInventoryPage> createState() => _AdminInventoryPageState();
}

class _AdminInventoryPageState extends State<AdminInventoryPage>
    with DialogControllers {
  /// Stock edit awaiting repository confirmation — drives the verified
  /// "stock updated" snackbar in the listener below.
  bool _awaitingStockUpdate = false;

  @override
  void dispose() {
    disposeDialogControllers();
    for (final notifier in _dialogErrors) {
      notifier.dispose();
    }
    _searchController.dispose();
    super.dispose();
  }

  /// Stock-entry error shown under the dialog's field when Update is pressed
  /// with blank or non-numeric input — never silently coerced to 0. A
  /// [ValueNotifier] because the dialog is a separate route that does not
  /// rebuild when the page's setState runs.
  final List<ValueNotifier<String?>> _dialogErrors = [];

  /// Local filter over the loaded low-stock rows. The RPC returns the whole
  /// alert list, so narrowing it needs no second query.
  final _searchController = TextEditingController();
  String _query = '';

  ValueNotifier<String?> _newDialogError() {
    final notifier = ValueNotifier<String?>(null);
    _dialogErrors.add(notifier);
    return notifier;
  }

  @override
  void initState() {
    super.initState();
    context.read<AdminLowStockCubit>().loadLowStockProducts();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l10n.inventory)),
      body: BlocListener<AdminLowStockCubit, AdminLowStockState>(
        listener: (context, state) {
          // Optimistic acks lie when the write fails; confirm only what
          // the repository actually did.
          if (state.status == AdminStatus.error) {
            if (_awaitingStockUpdate) {
              showFloatingError(
                context,
                failureText(context.l10n,
                    code: state.errorCode,
                    message: state.errorMessage,
                    fallback: context.l10n.errorTitle),
              );
            }
            _awaitingStockUpdate = false;
          } else if (_awaitingStockUpdate &&
              state.status == AdminStatus.ready) {
            showConfirmation(context, context.l10n.stockUpdated);
            _awaitingStockUpdate = false;
          }
        },
        child: BlocBuilder<AdminLowStockCubit, AdminLowStockState>(
          builder: (context, state) {
            if (state.status == AdminStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminStatus.error) {
              // A failed load must not render as "all stock healthy" —
              // that lies to the person managing inventory.
              return AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                onRetry: () =>
                    context.read<AdminLowStockCubit>().loadLowStockProducts(),
              );
            }
            final products = state.products;
            if (products.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle_outline,
                        size: 64, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 16),
                    Text(l10n.allStockLevelsHealthy),
                  ],
                ),
              );
            }
            final query = _query.trim().toLowerCase();
            final visible = query.isEmpty
                ? products
                : products
                    .where((p) =>
                        p.productName.toLowerCase().contains(query) ||
                        p.variantLabel.toLowerCase().contains(query))
                    .toList();
            final totalStock = visible.fold<int>(0, (sum, p) => sum + p.stock);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
                  child: TextField(
                    key: const ValueKey('adminInventorySearch'),
                    controller: _searchController,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: l10n.adminSearchInventory,
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      '${l10n.variants}: ${visible.length} • '
                      '${l10n.adminVariantStock(totalStock)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: visible.isEmpty
                      ? Center(child: Text(l10n.noResultsFound))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: visible.length,
                          itemBuilder: (_, i) => AdminStockTile(
                            product: visible[i],
                            onEditRequested: () => _showStockDialog(visible[i]),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Opens the stock dialog for [product]. Lives on the page State (not
  /// the tile) so the field controller is disposed with the page instead
  /// of while the dialog's exit animation still has the TextField mounted.
  Future<void> _showStockDialog(LowStockVariant product) async {
    // Let the tapped row's frame finish rendering before pushing the dialog;
    // a slow device can otherwise starve the route's opening frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final ctrl = newDialogController(product.stock.toString());
    final entryError = _newDialogError();
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.l10n.updateStock),
        content: ValueListenableBuilder<String?>(
          valueListenable: entryError,
          builder: (context, error, _) => TextField(
            key: const ValueKey('adminStockField'),
            controller: ctrl,
            keyboardType: TextInputType.number,
            onChanged: (_) {
              // First keystroke clears a visible rejection.
              if (entryError.value != null) {
                entryError.value = null;
              }
            },
            decoration: InputDecoration(
              labelText: context.l10n.newStockLevel,
              errorText: error,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final newStock = int.tryParse(ctrl.text.trim());
              if (newStock == null || newStock < 0) {
                hapticWarning();
                entryError.value = switch (newStock) {
                  null when ctrl.text.trim().isEmpty =>
                    context.l10n.fieldRequired,
                  null => context.l10n.enterValidNumber,
                  _ => context.l10n.stockCannotBeNegative,
                };
                return;
              }
              hapticTap();
              _awaitingStockUpdate = true;
              context.read<AdminLowStockCubit>().updateStock(
                    product.variantId,
                    newStock,
                  );
              Navigator.pop(context);
            },
            child: Text(context.l10n.update),
          ),
        ],
      ),
    );
  }
}
