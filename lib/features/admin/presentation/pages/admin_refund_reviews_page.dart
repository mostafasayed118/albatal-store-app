import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../generated/l10n/app_localizations.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/utils/app_date_formats.dart';
import '../../domain/entities/paymob_refund_review.dart';
import '../../domain/repositories/admin_refund_reviews_port.dart';
import '../cubit/admin_refund_reviews_cubit.dart';
import '../widgets/admin_error_feedback.dart';

/// Admin Paymob refund review: list captured payments that arrived
/// after their order expired (or mismatched), then approve (records
/// the manual refund + closes the queue row server-side) or reject
/// (note required; the order stays flagged for refund).
///
/// Reads come from `list_paymob_refund_reviews('pending')` and writes
/// from `review_paymob_refund_review` (migration 098). The router
/// resolves the port at the composition root; widget tests inject a
/// cubit and/or a fake port.
class AdminRefundReviewsPage extends StatefulWidget {
  const AdminRefundReviewsPage({
    super.key,
    this.cubit,
    this.repository,
  }) : assert(cubit != null || repository != null,
            'Provide either cubit or repository.');

  final AdminRefundReviewsCubit? cubit;
  final AdminRefundReviewsPort? repository;

  @override
  State<AdminRefundReviewsPage> createState() => _AdminRefundReviewsPageState();
}

class _AdminRefundReviewsPageState extends State<AdminRefundReviewsPage> {
  late final AdminRefundReviewsCubit _cubit;
  bool _ownsCubit = false;

  @override
  void initState() {
    super.initState();
    final injected = widget.cubit;
    _cubit =
        injected ?? AdminRefundReviewsCubit(repository: widget.repository!);
    _ownsCubit = injected == null;
    _cubit.load();
  }

  @override
  void dispose() {
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AdminRefundReviewsCubit>.value(
      value: _cubit,
      child: const _AdminRefundReviewsView(),
    );
  }
}

final class _AdminRefundReviewsView extends StatelessWidget {
  const _AdminRefundReviewsView();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l.adminRefundReviewsTitle)),
      body: BlocListener<AdminRefundReviewsCubit, AdminRefundReviewsState>(
        listenWhen: (previous, current) =>
            current.lastAction != null &&
            current.lastAction != previous.lastAction,
        listener: (context, state) {
          final action = state.lastAction;
          if (action == null) return;
          if (action.failed) {
            showFloatingError(
              context,
              _reviewFailureText(context, state.errorCode),
            );
          } else {
            showConfirmation(
              context,
              action.approve
                  ? l.adminRefundRevApproved
                  : l.adminRefundRevRejected,
            );
          }
        },
        child: BlocBuilder<AdminRefundReviewsCubit, AdminRefundReviewsState>(
          builder: (context, state) {
            if (state.status == AdminRefundReviewsStatus.initial ||
                state.status == AdminRefundReviewsStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminRefundReviewsStatus.error) {
              return AdminErrorFeedback(
                // Feature codes are resolved here so the English
                // diagnosis never reaches the admin (InstaPay pattern).
                errorMessage: _loadFailureText(
                    context, state.errorCode, state.errorMessage),
                fallback: l.adminRefundReviewsLoadFailed,
                title: l.adminRefundReviewsLoadFailed,
                onRetry: () => context.read<AdminRefundReviewsCubit>().load(),
              );
            }
            return RefreshIndicator(
              onRefresh: () => context.read<AdminRefundReviewsCubit>().load(),
              child: state.reviews.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.all(32),
                          child: FeedbackView(
                            type: FeedbackViewType.empty,
                            icon: Icons.payments_outlined,
                            title: l.adminRefundReviewsEmpty,
                            body: l.adminRefundReviewsSubtitle,
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsetsDirectional.all(16),
                      itemCount: state.reviews.length + 1,
                      separatorBuilder: (context, i) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return Padding(
                            padding:
                                const EdgeInsetsDirectional.only(bottom: 8),
                            child: Text(
                              l.adminRefundReviewsSubtitle,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          );
                        }
                        final review = state.reviews[i - 1];
                        return _RefundReviewCard(
                          review: review,
                          reviewing: state.isReviewing(review.id),
                          onViewOrder: review.orderId == null
                              ? null
                              : () => context
                                  .push(Routes.adminOrder(review.orderId!)),
                          onApprove: () =>
                              _confirm(context, review, approve: true),
                          onReject: () =>
                              _confirm(context, review, approve: false),
                        );
                      },
                    ),
            );
          },
        ),
      ),
    );
  }

  /// Approve (note optional) records the refund server-side; reject
  /// (note REQUIRED) only dismisses the queue row. The dialog returns
  /// the typed note, or null when cancelled.
  Future<void> _confirm(
    BuildContext context,
    PaymobRefundReview review, {
    required bool approve,
  }) async {
    final l = context.l10n;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _ReviewDialog(
        title: approve ? l.adminRefundRevApprove : l.adminRefundRevReject,
        body: approve
            ? l.adminRefundRevConfirmApprove
            : l.adminRefundRevConfirmReject,
        confirmLabel:
            approve ? l.adminRefundRevApprove : l.adminRefundRevReject,
        noteLabel: l.adminRefundRevNote,
        noteHint: approve ? null : l.adminRefundRevNoteHintReject,
        noteRequired: !approve,
      ),
    );
    if (note == null || !context.mounted) return;
    final cubit = context.read<AdminRefundReviewsCubit>();
    final trimmed = note.trim();
    if (approve) {
      await cubit.approve(review.id, note: trimmed.isEmpty ? null : trimmed);
    } else {
      await cubit.reject(review.id, note: trimmed);
    }
  }
}

/// Approve/reject confirmation with an optional-or-required note.
///
/// Returns the note text (possibly empty) on confirm, null on cancel.
/// The confirm button stays disabled while a required note is blank —
/// rejection without an explanation is refused here AND by the RPC.
final class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.noteLabel,
    this.noteHint,
    required this.noteRequired,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String noteLabel;
  final String? noteHint;
  final bool noteRequired;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
      !widget.noteRequired || _noteController.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.body),
          const SizedBox(height: 16),
          TextField(
            controller: _noteController,
            maxLines: 2,
            minLines: 1,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.noteLabel,
              hintText: widget.noteHint,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _canConfirm
              ? () => Navigator.pop(context, _noteController.text)
              : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// One queue row: order handle, captured amount, reason, provider
/// transaction, queue time, and the review actions.
final class _RefundReviewCard extends StatelessWidget {
  const _RefundReviewCard({
    required this.review,
    required this.reviewing,
    required this.onViewOrder,
    required this.onApprove,
    required this.onReject,
  });

  final PaymobRefundReview review;
  final bool reviewing;
  final VoidCallback? onViewOrder;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final amountText = review.currency == 'EGP'
        ? moneyText(l, review.amount)
        : '${moneyText(l, review.amount)} ${review.currency}';
    return AppCard(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              review.orderId == null
                  ? l.adminRefundRevNoOrder
                  : '${l.adminRefundRevOrder} #${review.shortOrderId}',
              style: theme.textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              amountText,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            _LabeledValue(
              label: l.adminRefundRevReason,
              value: _reasonText(l, review.reason),
            ),
            _LabeledValue(
              label: l.adminRefundRevTxn,
              value: review.paymobTxnId,
            ),
            _LabeledValue(
              label: l.adminRefundRevCreated,
              value: AppDateFormats.dayMonthYearTime(l.localeName)
                  .format(review.createdAt),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onViewOrder != null)
                  OutlinedButton(
                    onPressed: reviewing ? null : onViewOrder,
                    child: Text(l.adminRefundRevViewOrder),
                  ),
                OutlinedButton(
                  onPressed: reviewing ? null : onReject,
                  child: Text(l.adminRefundRevReject),
                ),
                FilledButton(
                  onPressed: reviewing ? null : onApprove,
                  child: Text(l.adminRefundRevApprove),
                ),
                if (reviewing)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _LabeledValue extends StatelessWidget {
  const _LabeledValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            TextSpan(text: value, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

String _reasonText(AppLocalizations l, String reason) => switch (reason) {
      PaymobRefundReason.amountMismatch => l.adminRefundRevReasonAmountMismatch,
      PaymobRefundReason.currencyMismatch =>
        l.adminRefundRevReasonCurrencyMismatch,
      _ => l.adminRefundRevReasonPaidAfterExpiry,
    };

/// Review failures are feature-coded; the only one with dedicated
/// local copy is the admin gate. Everything else collapses to the
/// generic review-failed copy — the queue row stays actionable.
String _reviewFailureText(BuildContext context, String? code) {
  final l = context.l10n;
  return code == kAdminRefundReviewsAccessDenied
      ? l.adminFailureAccessDenied
      : l.adminRefundReviewsReviewFailed;
}

/// Resolves the queue-load failure: the feature's own codes localize
/// here, any shared code goes through [failureText], and only the
/// remaining server prose is shown verbatim.
String _loadFailureText(BuildContext context, String? code, String? message) {
  final l = context.l10n;
  if (code == kAdminRefundReviewsAccessDenied) {
    return l.adminFailureAccessDenied;
  }
  if (code == kAdminRefundReviewsLoadFailed) {
    return l.adminRefundReviewsLoadFailed;
  }
  return failureText(
    l,
    code: code,
    message: message,
    fallback: l.adminRefundReviewsLoadFailed,
  );
}
