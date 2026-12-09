import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';

import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/invoice/invoice_labels.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/services/logger.dart';
import '../../../../shared/utils/app_date_formats.dart';
import '../../domain/entities/admin_order.dart';
import '../../domain/invoice/invoice_pdf_builder.dart';
import '../cubit/admin_cubit.dart';
import '../widgets/dialog_controllers.dart';
import '../widgets/membership_tier_dialog.dart';
import '../widgets/order_detail_cards.dart';

/// Admin order detail — view items, update status, add tracking.
class AdminOrderDetailPage extends StatefulWidget {
  const AdminOrderDetailPage({super.key, required this.orderId});

  final String orderId;

  @override
  State<AdminOrderDetailPage> createState() => _AdminOrderDetailPageState();
}

class _AdminOrderDetailPageState extends State<AdminOrderDetailPage>
    with DialogControllers {
  /// Status transition awaiting repository confirmation — drives the
  /// verified "updated" snackbar in the listener below.
  AdminOrderStatus? _awaitedStatus;

  /// Membership-tier change awaiting repository confirmation — same
  /// verified-ack contract as [_awaitedStatus] for the tier control.
  String? _awaitedTier;

  /// Shown under the tracking field when Confirm is pressed with an empty
  /// input; a shipment must always carry a tracking number. A [ValueNotifier]
  /// because the dialog is a separate route that does not rebuild when the
  /// page's setState runs.
  final List<ValueNotifier<String?>> _dialogErrors = [];

  ValueNotifier<String?> _newDialogError() {
    final notifier = ValueNotifier<String?>(null);
    _dialogErrors.add(notifier);
    return notifier;
  }

  @override
  void dispose() {
    // Dialog controllers free via the shared mixin (never synchronously
    // when showDialog returns — the exit animation still has them mounted).
    disposeDialogControllers();
    for (final notifier in _dialogErrors) {
      notifier.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    context.read<AdminCubit>().loadOrderDetails(widget.orderId);
  }

  /// Loads the invoice logo, degrading to a logo-less PDF when the asset
  /// cannot be read (invoices must never fail because of branding).
  Future<Uint8List?> _invoiceLogoBytes() async {
    try {
      final logo = await rootBundle.load('assets/brand/logo_mark_on_light.png');
      return logo.buffer.asUint8List(logo.offsetInBytes, logo.lengthInBytes);
    } catch (error) {
      Log.w('invoice logo unavailable; building without it.', error: error);
      return null;
    }
  }

  Future<Uint8List?> _invoiceFontBytes() async {
    try {
      final font =
          await rootBundle.load('assets/fonts/NotoSansArabic-Variable.ttf');
      return font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes);
    } catch (error) {
      Log.w('Arabic invoice font unavailable; using the built-in font.',
          error: error);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Short ids arrive via deep links (bad notifications, stale links);
    // substring(0, 8) on those used to throw a RangeError on first build.
    final shortId = widget.orderId.length <= 8
        ? widget.orderId
        : widget.orderId.substring(0, 8);
    return ResponsiveScaffold(
      appBar: AppBar(
        title: Text('${l10n.order} #$shortId...'),
        actions: [
          // §16: branded invoice PDF from the loaded detail (requires
          // line items; hidden until the detail query has resolved them).
          BlocBuilder<AdminCubit, AdminState>(
            buildWhen: (a, b) => a.selectedOrder != b.selectedOrder,
            builder: (context, state) {
              final order = state.selectedOrder;
              if (order == null ||
                  order.id != widget.orderId ||
                  order.items.isEmpty) {
                return const SizedBox.shrink();
              }
              return IconButton(
                tooltip: l10n.invoiceSave,
                onPressed: () async {
                  // Read the locale before the first await (build-context
                  // async gap); the builder is locale-driven from here on.
                  final languageCode =
                      Localizations.localeOf(context).languageCode;
                  // P1-14: resolve the PDF labels from the active
                  // localizations before the first await; the pure-Dart
                  // builder cannot read them on its isolate.
                  final labels = invoiceLabels(l10n);
                  final logoBytes = await _invoiceLogoBytes();
                  // A-15: the active locale drives labels, date, money and
                  // direction. Arabic needs the embedded OFL font; the
                  // builder fails closed rather than shipping empty glyphs.
                  final arabic = InvoicePdfBuilder.isRtl(languageCode);
                  final fontBytes = arabic ? await _invoiceFontBytes() : null;
                  final bytes = await const InvoicePdfBuilder().build(
                    order,
                    labels: labels,
                    logoPng: logoBytes,
                    arabicFont: fontBytes,
                    languageCode: languageCode,
                    dateLabel: AppDateFormats.dayMonthYear(languageCode)
                        .format(order.placedAt.toLocal()),
                  );
                  await Printing.sharePdf(
                      bytes: bytes, filename: 'invoice-${order.id}.pdf');
                },
                icon: const Icon(Icons.picture_as_pdf_outlined),
              );
            },
          ),
        ],
      ),
      body: BlocListener<AdminCubit, AdminState>(
        listener: (context, state) {
          // Optimistic acks lie when the transition fails; confirm only
          // what the repository actually did.
          if (state.status == AdminStatus.error) {
            if (_awaitedStatus != null || _awaitedTier != null) {
              showFloatingError(
                context,
                failureText(context.l10n,
                    code: state.errorCode,
                    message: state.errorMessage,
                    fallback: context.l10n.errorTitle),
              );
            }
            _awaitedStatus = null;
            _awaitedTier = null;
          } else if (state.status == AdminStatus.ready &&
              _awaitedStatus != null &&
              state.selectedOrder?.status == _awaitedStatus) {
            final status = _awaitedStatus!;
            showConfirmation(
              context,
              status == AdminOrderStatus.refunded
                  ? context.l10n.adminRefundRecorded
                  : context.l10n.orderStatusUpdatedTo(status.name),
            );
            _awaitedStatus = null;
          } else if (state.status == AdminStatus.ready &&
              _awaitedTier != null &&
              state.selectedOrder?.customerTier == _awaitedTier) {
            showConfirmation(context, context.l10n.membershipTierUpdated);
            _awaitedTier = null;
          }
        },
        child: BlocBuilder<AdminCubit, AdminState>(
          builder: (context, state) {
            if (state.status == AdminStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            final order = state.selectedOrder;
            // P1-5: the page is addressed by widget.orderId; a selected
            // order for any other id is stale (previous detail, or a
            // superseded in-flight read) and must never render.
            if (order == null || order.id != widget.orderId) {
              // Unknown id (stale deep link) must not dead-end: same
              // language as every other error state, with a way back.
              return FeedbackView(
                type: FeedbackViewType.error,
                title: l10n.orderNotFound,
                actionLabel: l10n.retry,
                onAction: () =>
                    context.read<AdminCubit>().loadOrderDetails(widget.orderId),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                OrderStatusCard(order: order),
                if (order.refundNeeded) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(Icons.assignment_return_outlined,
                              color: Theme.of(context).colorScheme.error),
                          const SizedBox(width: 8),
                          Expanded(child: Text(l10n.refundNeeded)),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                CustomerCard(
                  order: order,
                  onChangeTier: () => _showTierDialog(order),
                ),
                const SizedBox(height: 16),
                OrderItemsCard(order: order),
                const SizedBox(height: 16),
                DeliveryAddressCard(order: order),
                const SizedBox(height: 16),
                FulfillmentActions(
                  order: order,
                  onStatusInvoked: (status) => _awaitedStatus = status,
                  onShipRequested: () => _showTrackingDialog(order),
                  onRefundRequested: () => _showRefundDialog(order),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Opens the refund dialog for [order]. The note is optional and the
  /// provider transfer is manual by design; the confirmation only appears
  /// after the reloaded order actually reads refunded.
  Future<void> _showRefundDialog(AdminOrder order) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final noteCtrl = newDialogController();
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.l10n.adminMarkRefunded),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.adminMarkRefundedConfirm),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('adminRefundNote'),
              controller: noteCtrl,
              decoration:
                  InputDecoration(labelText: context.l10n.adminRefundNote),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final note = noteCtrl.text.trim();
              _awaitedStatus = AdminOrderStatus.refunded;
              context.read<AdminCubit>().markRefunded(
                    order.id,
                    note: note.isEmpty ? null : note,
                  );
              Navigator.pop(context);
            },
            child: Text(context.l10n.confirm),
          ),
        ],
      ),
    );
  }

  /// Opens the tracking dialog for [order]. Lives on the page State (not
  /// the card) so the field controllers are disposed with the page instead
  /// of while the dialog's exit animation still has the TextFields mounted.
  Future<void> _showTrackingDialog(AdminOrder order) async {
    // Let the tapped row's frame finish rendering before pushing the dialog;
    // a slow device can otherwise starve the route's opening frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final carrierCtrl = newDialogController();
    final trackingCtrl = newDialogController();
    final trackingError = _newDialogError();
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.l10n.addTrackingDetails),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: carrierCtrl,
                decoration: InputDecoration(
                  labelText: context.l10n.carrier,
                ),
              ),
              const SizedBox(height: 12),
              ValueListenableBuilder<String?>(
                valueListenable: trackingError,
                builder: (context, error, _) => TextField(
                  controller: trackingCtrl,
                  onChanged: (_) {
                    // First keystroke clears a visible rejection.
                    if (trackingError.value != null) {
                      trackingError.value = null;
                    }
                  },
                  decoration: InputDecoration(
                    labelText: context.l10n.trackingNumber,
                    errorText: error,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final tracking = trackingCtrl.text.trim();
              if (tracking.isEmpty) {
                hapticWarning();
                trackingError.value = context.l10n.fieldRequired;
                return;
              }
              hapticWarning();
              _awaitedStatus = AdminOrderStatus.shipped;
              final carrier = carrierCtrl.text.trim();
              context.read<AdminCubit>().updateOrderStatus(
                    order.id,
                    AdminOrderStatus.shipped,
                    trackingNumber: tracking,
                    carrier: carrier.isEmpty ? null : carrier,
                  );
              Navigator.pop(context);
            },
            child: Text(context.l10n.confirm),
          ),
        ],
      ),
    );
  }

  /// Opens the membership-tier dialog for [order]. Lifecycle belongs to
  /// the page State for the same reason as the tracking dialog: this is a
  /// separate route and must not be disposed mid-animation.
  ///
  /// The picker itself lives in [showMembershipTierDialog] so the order
  /// card and the customer directory cannot drift apart; only the write is
  /// page-specific.
  Future<void> _showTierDialog(AdminOrder order) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final profileId = order.customerId;
    if (profileId == null) return;
    // Captured from the page State's context BEFORE the dialog route is
    // pushed: the dialog builds above the BlocProvider, so the write below
    // must not resolve the cubit through the dialog's own context.
    final cubit = context.read<AdminCubit>();
    final selection = await showMembershipTierDialog(
      context,
      currentTier: order.customerTier,
    );
    // Null means cancelled or unchanged — never write, never ack.
    if (selection == null) return;
    // Optimistic nothing; the ack below is earned by the repository
    // result (see the listener in build).
    hapticWarning();
    _awaitedTier = selection;
    await cubit.setMembershipTier(profileId, selection);
  }
}
