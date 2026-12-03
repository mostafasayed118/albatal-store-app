import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/entities/collection.dart';
import '../../../../../core/error/result.dart';
import '../../../../../shared/components/app_card.dart';
import '../../../../../shared/components/feedback_view.dart';
import '../../../../../shared/components/responsive_scaffold.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../../../../shared/l10n/failure_copy.dart';
import '../../cubit/admin_collections_cubit.dart';
import '../admin_error_feedback.dart';
import 'admin_collection_editor_sheet.dart';

/// Admin collection list + editor launcher (migration 092).
final class AdminCollectionsView extends StatelessWidget {
  const AdminCollectionsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocListener<AdminCollectionsCubit, AdminCollectionsState>(
      listenWhen: (previous, current) =>
          current.saveError != null &&
          (previous.saveError != current.saveError ||
              previous.saveErrorCode != current.saveErrorCode),
      listener: (context, state) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureText(
              context.l10n,
              code: state.saveErrorCode,
              message: state.saveError,
              fallback: context.l10n.failureSave,
            )),
          ),
        );
        context.read<AdminCollectionsCubit>().clearSaveError();
      },
      child: ResponsiveScaffold(
        appBar: AppBar(title: Text(l.adminCollections)),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openEditor(context, null),
          icon: const Icon(Icons.add),
          label: Text(l.adminCollectionNew),
        ),
        body: BlocBuilder<AdminCollectionsCubit, AdminCollectionsState>(
          builder: (context, state) {
            if (state.status == AdminCollectionsStatus.loading) {
              return const FeedbackView(type: FeedbackViewType.loading);
            }
            if (state.status == AdminCollectionsStatus.error) {
              return AdminErrorFeedback(
                errorCode: state.errorCode,
                errorMessage: state.errorMessage,
                fallback: l.failureLoad,
                onRetry: () => context.read<AdminCollectionsCubit>().load(),
              );
            }
            if (state.collections.isEmpty) {
              return FeedbackView(
                type: FeedbackViewType.empty,
                icon: Icons.collections_bookmark_outlined,
                title: l.adminCollections,
                body: l.adminCollectionsEmpty,
              );
            }
            return ListView.separated(
              padding: const EdgeInsetsDirectional.all(16),
              itemCount: state.collections.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final collection = state.collections[index];
                return AppCard(
                  child: ListTile(
                    leading: const Icon(Icons.collections_bookmark_outlined),
                    title: Text(collection.name),
                    subtitle: Text(
                      collection.description?.trim().isNotEmpty ?? false
                          ? collection.description!
                          : collection.slug,
                    ),
                    trailing: Switch(
                      value: collection.isActive,
                      onChanged: (active) => context
                          .read<AdminCollectionsCubit>()
                          .setActive(collection.id, active),
                    ),
                    onTap: () => _openEditor(context, collection),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, Collection? collection) async {
    final cubit = context.read<AdminCollectionsCubit>();
    var productIds = const <String>[];
    if (collection != null) {
      final result = await cubit.productIds(collection.id);
      if (!context.mounted) return;
      switch (result) {
        case Success(:final value):
          productIds = value;
        case Failure(:final error):
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(failureText(
                context.l10n,
                code: error.code,
                message: error.message,
                fallback: context.l10n.failureLoad,
              )),
            ),
          );
          return;
      }
    }
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AdminCollectionEditorSheet(
        cubit: cubit,
        collection: collection,
        products: cubit.state.products,
        initialProductIds: productIds,
      ),
    );
  }
}
