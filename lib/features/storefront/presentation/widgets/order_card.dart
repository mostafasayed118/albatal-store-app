import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/result.dart';
import '../../../../generated/l10n/app_localizations.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/utils/app_date_formats.dart';
import '../cubit/orders_cubit.dart';
import '../cubit/reorder_cubit.dart';
import 'order_status_timeline.dart';
import 'status_progress.dart';

/// Single order card with Stitch surface + outlineVariant border (16dp) + primaryContainer status pill.
///
/// Tapping the card expands a detail area holding the order-status
/// timeline (#4). Collapsed content is unchanged, so the orders list
/// behavior is preserved.
class OrderCard extends StatefulWidget {
  const OrderCard({
    super.key,
    required this.order,
    required this.isCompleted,
    required this.scheme,
    this.onCancel,
    this.isCancelling = false,
    this.onInvoice,
  });
  final Order order;
  final bool isCompleted;
  final ColorScheme scheme;

  /// Server-backed cancellation. Null hides the action (pre-DI tests /
  /// terminal orders); the cubit reloads the list from the server after it
  /// succeeds, so no optimistic status flip happens here.
  final Future<Result<void>> Function(Order order)? onCancel;
  final bool isCancelling;

  /// Customer invoice entry point (design screen 22). Null hides it.
  final void Function(Order order)? onInvoice;

  @override
  State<OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends State<OrderCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = widget.scheme;
    final o = widget.order;
    final firstProductName = o.items.isEmpty ? '' : o.items.first.product.name;
    final isActive = !widget.isCompleted && o.status != OrderStatus.cancelled;

    return AppCard(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('#${o.id}',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  // Stitch pill status chip: primaryContainer fill when applicable.
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _statusLabel(o.status, l),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    color: scheme.onSurface.withValues(alpha: .6),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('$firstProductName · ${l.itemsCount(o.itemCount)}'),
              const SizedBox(height: 12),
              if (isActive)
                StatusProgress(
                  key: ValueKey('orderTracker_${o.id}'),
                  status: o.status,
                  scheme: scheme,
                )
              else
                // Closed orders show their own outcome + date — never a
                // hardcoded 'Delivered' (live-found 2026-09-04: just-paid
                // orders read 'Delivered · today').
                Text(
                    '${_closedLabel(o.status, l)} · ${_fmtDate(o.placedAt, l.localeName)}',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: scheme.primary)),
              if (_expanded) ...[
                const Divider(height: 24),
                if (o.carrier != null && o.carrier!.isNotEmpty) ...[
                  _InfoRow(
                    icon: Icons.local_shipping_outlined,
                    label: l.carrier,
                    value: o.carrier!,
                    scheme: scheme,
                  ),
                  const SizedBox(height: 8),
                ],
                if (o.trackingNumber != null &&
                    o.trackingNumber!.isNotEmpty) ...[
                  Row(
                    children: [
                      Icon(Icons.confirmation_number_outlined,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${l.trackingNumber}: ${o.trackingNumber}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: l.instapayCopy,
                        onPressed: () => _copyTracking(o.trackingNumber!),
                        icon: const Icon(Icons.copy, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Text(l.orderTimelineTitle,
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 12),
                // Per-step timestamps degrade gracefully: the orders API
                // exposes only placedAt today.
                OrderStatusTimeline(
                  status: o.status,
                  scheme: scheme,
                  placedAt: o.placedAt,
                ),
              ],
              const SizedBox(height: 4),
              // §6: one-tap reorder — every line is re-validated against
              // the live catalog and stock inside ReorderCubit.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton.icon(
                      key: ValueKey('orderTrack_${o.id}'),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: const Icon(Icons.local_shipping_outlined),
                      label: Text(l.trackOrder),
                    ),
                    TextButton.icon(
                      key: ValueKey('orderReorder_${o.id}'),
                      onPressed: o.items.isEmpty
                          ? null
                          : () => context.read<ReorderCubit>().reorder(o),
                      icon: const Icon(Icons.restart_alt),
                      label: Text(l.reorder),
                    ),
                    if (widget.onInvoice != null)
                      TextButton.icon(
                        key: ValueKey('orderInvoice_${o.id}'),
                        onPressed: () => widget.onInvoice!(o),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(l.customerInvoice),
                      ),
                    if (_canCancel && widget.onCancel != null)
                      TextButton.icon(
                        onPressed: widget.isCancelling ? null : _cancel,
                        icon: widget.isCancelling
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.cancel_outlined),
                        label: Text(l.cancelOrder),
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _canCancel =>
      widget.order.status == OrderStatus.pending ||
      widget.order.status == OrderStatus.placed ||
      widget.order.status == OrderStatus.paid;

  Future<void> _cancel() async {
    final l = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l.cancelOrderConfirmTitle),
        content: Text(l.cancelOrderConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l.cancelOrderConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await widget.onCancel!(widget.order);
    if (!mounted) return;
    result.when(
      success: (_) => showConfirmation(context, l.cancelOrderSuccess),
      failure: (error) => showFloatingError(
        context,
        failureText(
          l,
          code: error.code,
          message: error.message,
          fallback: l.cancelOrderFailed,
        ),
      ),
    );
  }

  Future<void> _copyTracking(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    showConfirmation(context, context.l10n.trackingCopied);
  }

  String _statusLabel(OrderStatus s, AppLocalizations l) => switch (s) {
        OrderStatus.pending => l.placed,
        OrderStatus.placed => l.placed,
        OrderStatus.paid => l.paid,
        OrderStatus.processing => l.processing,
        OrderStatus.shipped => l.shipped,
        OrderStatus.delivered => l.delivered,
        OrderStatus.cancelled => l.cancelled,
        OrderStatus.refunded => l.cancelled,
        OrderStatus.expired => l.cancelled,
      };

  String _closedLabel(OrderStatus s, AppLocalizations l) => switch (s) {
        OrderStatus.delivered => l.delivered,
        OrderStatus.paid => l.paid,
        _ => l.cancelled,
      };
}

/// Locale-aware closed-order date — month names follow the UI locale via
/// intl (the old hardcoded English list leaked "Jan…Dec" into AR history).
String _fmtDate(DateTime d, String locale) =>
    AppDateFormats.dayMonthYear(locale).format(d);

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.scheme,
  });

  final IconData icon;
  final String label;
  final String value;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label: $value',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      );
}
