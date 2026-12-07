import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/utils/app_date_formats.dart';
import '../../domain/entities/instapay_proof.dart';
import '../../domain/repositories/admin_instapay_port.dart';
import '../cubit/admin_instapay_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dialog_controllers.dart';
part '../widgets/instapay/proof_card.dart';
part '../widgets/instapay/ocr_hints.dart';
part '../widgets/instapay/proof_thumbnail.dart';

/// Admin InstaPay proof review: list pending transfer proofs, preview the
/// screenshot, then approve or reject.
///
/// Closes the verified end-to-end break where customers could submit proofs
/// but no admin surface could act on them. Reads come from
/// `admin_list_instapay_proofs()` (migration 082); writes go through the
/// `instapay-review` edge function, which owns the transaction that marks the
/// payment successful and the order paid.
///
/// The router resolves [repository] at the composition root (audit P1);
/// widget tests inject a [cubit] and/or a fake port. A cubit-only injection
/// still renders the queue — only proof thumbnails degrade to the missing
/// placeholder without a port.
class AdminInstapayReviewsPage extends StatefulWidget {
  const AdminInstapayReviewsPage({
    super.key,
    this.cubit,
    this.repository,
  }) : assert(cubit != null || repository != null,
            'Provide either cubit or repository.');

  final AdminInstapayCubit? cubit;
  final AdminInstapayPort? repository;

  @override
  State<AdminInstapayReviewsPage> createState() =>
      _AdminInstapayReviewsPageState();
}

class _AdminInstapayReviewsPageState extends State<AdminInstapayReviewsPage> {
  late final AdminInstapayCubit _cubit;
  bool _ownsCubit = false;

  @override
  void initState() {
    super.initState();
    final injected = widget.cubit;
    _cubit = injected ?? AdminInstapayCubit(repository: widget.repository!);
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
    return BlocProvider<AdminInstapayCubit>.value(
      value: _cubit,
      child: _AdminInstapayView(repository: widget.repository),
    );
  }
}

final class _AdminInstapayView extends StatefulWidget {
  const _AdminInstapayView({this.repository});

  final AdminInstapayPort? repository;

  @override
  State<_AdminInstapayView> createState() => _AdminInstapayViewState();
}

class _AdminInstapayViewState extends State<_AdminInstapayView>
    with DialogControllers {
  @override
  void dispose() {
    // Reject dialogs own a note TextField; free its controller with the page,
    // never while the dialog's exit animation still has it mounted.
    disposeDialogControllers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l.adminInstapayTitle)),
      body: BlocListener<AdminInstapayCubit, AdminInstapayState>(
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
                  ? l.adminInstapayApproved
                  : l.adminInstapayRejected,
            );
          }
        },
        child: BlocBuilder<AdminInstapayCubit, AdminInstapayState>(
          builder: (context, state) {
            if (state.status == AdminInstapayStatus.initial ||
                state.status == AdminInstapayStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminInstapayStatus.error) {
              return AdminErrorFeedback(
                // InstaPay codes are feature-owned; resolve them here so the
                // English diagnosis message never reaches the admin.
                errorMessage: _loadFailureText(
                    context, state.errorCode, state.errorMessage),
                fallback: l.adminInstapayLoadFailed,
                title: l.adminInstapayLoadFailed,
                onRetry: () => context.read<AdminInstapayCubit>().load(),
              );
            }
            return RefreshIndicator(
              onRefresh: () => context.read<AdminInstapayCubit>().load(),
              child: state.proofs.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.all(32),
                          child: FeedbackView(
                            type: FeedbackViewType.empty,
                            icon: Icons.account_balance_outlined,
                            title: l.adminInstapayEmpty,
                            body: l.adminInstapaySubtitle,
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsetsDirectional.all(16),
                      itemCount: state.proofs.length + 1,
                      separatorBuilder: (context, i) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return Padding(
                            padding:
                                const EdgeInsetsDirectional.only(bottom: 8),
                            child: Text(
                              l.adminInstapaySubtitle,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          );
                        }
                        final proof = state.proofs[i - 1];
                        return _ProofCard(
                          proof: proof,
                          repository: widget.repository,
                          reviewing: state.isReviewing(proof.proofId),
                          scanning: state.isScanning(proof.proofId),
                          ocr: state.ocrFor(proof.proofId),
                          onScan: () => _scan(proof),
                          onApprove: () => _confirmApprove(proof),
                          onReject: () => _confirmReject(proof),
                        );
                      },
                    ),
            );
          },
        ),
      ),
    );
  }

  /// Runs the OCR assist. The result is a hint; approval stays manual.
  Future<void> _scan(InstapayProof proof) async {
    final cubit = context.read<AdminInstapayCubit>();
    final ok = await cubit.scanProof(proof.proofId);
    if (!mounted || ok) return;
    // The store reports every scan failure as its own code, so the feature's
    // localized copy is the whole story; the raw English diagnosis never
    // reaches the admin.
    showFloatingError(context, context.l10n.adminFailureInstapayOcr);
  }

  Future<void> _confirmApprove(InstapayProof proof) => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.l10n.adminInstapayApprove),
          content: Text(context.l10n.adminInstapayConfirmApprove),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                context.read<AdminInstapayCubit>().approve(proof.proofId);
              },
              child: Text(context.l10n.adminInstapayApprove),
            ),
          ],
        ),
      );

  Future<void> _confirmReject(InstapayProof proof) {
    final noteController = newDialogController();
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(context.l10n.adminInstapayReject),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.adminInstapayConfirmReject),
            const SizedBox(height: 16),
            TextField(
              controller: noteController,
              maxLines: 2,
              minLines: 1,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: context.l10n.adminInstapayNote,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final note = noteController.text.trim();
              Navigator.pop(dialogContext);
              context.read<AdminInstapayCubit>().reject(
                    proof.proofId,
                    note: note.isEmpty ? null : note,
                  );
            },
            child: Text(context.l10n.adminInstapayReject),
          ),
        ],
      ),
    );
  }
}
