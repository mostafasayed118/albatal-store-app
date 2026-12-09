import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../shared/components/app_card.dart';
import '../../../../../shared/components/feedback_view.dart';
import '../../../../../shared/components/responsive_scaffold.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../cubit/admin_reviews_cubit.dart';
import '../admin_error_feedback.dart';

/// Pending-review moderation list — extracted from
/// `admin_reviews_page.dart` verbatim (was private `_AdminReviewsView`).
final class AdminReviewsView extends StatelessWidget {
  const AdminReviewsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l.reviewModeration)),
      body: BlocBuilder<AdminReviewsCubit, AdminReviewsState>(
        builder: (context, state) {
          if (state.status == AdminReviewsStatus.loading) {
            return const FeedbackView(type: FeedbackViewType.loading);
          }
          if (state.status == AdminReviewsStatus.error) {
            return AdminErrorFeedback(
              errorCode: state.errorCode,
              errorMessage: state.errorMessage,
              onRetry: () => context.read<AdminReviewsCubit>().load(),
            );
          }
          return RefreshIndicator(
            onRefresh: () => context.read<AdminReviewsCubit>().load(),
            child: state.pending.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.all(32),
                      child: Center(child: Text(l.noReviewsYet)),
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsetsDirectional.all(16),
                    itemCount: state.pending.length,
                    separatorBuilder: (context, i) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final r = state.pending[i];
                      return AppCard(
                        child: ListTile(
                          title: Text(r.text),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // P2-09: stars stay visual; the spoken
                              // label is the localized count.
                              Semantics(
                                label: l.reviewStarLabel(r.rating),
                                child: ExcludeSemantics(
                                  child:
                                      Text('${r.product} · ${'★' * r.rating}'),
                                ),
                              ),
                              if (r.adminReply != null)
                                Padding(
                                  padding:
                                      const EdgeInsetsDirectional.only(top: 4),
                                  child: Text(
                                    '${l.reviewShopReply}: ${r.adminReply}',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: l.reviewReplyTitle,
                                onPressed: () => _reply(context, r),
                                icon: const Icon(Icons.reply),
                              ),
                              IconButton(
                                tooltip: l.reviewApprove,
                                onPressed: () => context
                                    .read<AdminReviewsCubit>()
                                    .moderate(r.id, approve: true),
                                icon: const Icon(Icons.check),
                              ),
                              IconButton(
                                tooltip: l.reviewReject,
                                onPressed: () => context
                                    .read<AdminReviewsCubit>()
                                    .moderate(r.id, approve: false),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }

  Future<void> _reply(BuildContext context, PendingReview review) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _ReplyDialog(initial: review.adminReply ?? ''),
    );
    if (text == null || !context.mounted) return;
    await context.read<AdminReviewsCubit>().reply(review.id, text);
  }
}

/// Reply editor. Owns its controller: disposing it right after
/// `showDialog` returns trips "used after being disposed" while the
/// route is still animating out.
final class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog({required this.initial});

  final String initial;

  @override
  State<_ReplyDialog> createState() => _ReplyDialogState();
}

final class _ReplyDialogState extends State<_ReplyDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.reviewReplyTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        maxLength: 1000,
        decoration: InputDecoration(hintText: l.reviewReplyHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l.reviewReplySend),
        ),
      ],
    );
  }
}
