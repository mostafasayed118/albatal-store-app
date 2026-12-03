import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/collection.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/stitch/stitch_product_grid_card.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/theme/grid_delegate.dart';
import '../cubit/collection_cubit.dart';

/// Storefront collection page (migration 092): member products in the
/// order the admin saved them.
class CollectionPage extends StatelessWidget {
  const CollectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocBuilder<CollectionCubit, CollectionState>(
      builder: (context, state) {
        final detail = state.detail;
        return Scaffold(
          appBar: AppBar(
            title: Text(detail?.collection.name ?? l.collections),
          ),
          body: switch ((state.status, detail)) {
            (CollectionStatus.loading, _) ||
            (CollectionStatus.initial, _) =>
              const FeedbackView(type: FeedbackViewType.loading),
            (CollectionStatus.notFound, _) => FeedbackView(
                type: FeedbackViewType.empty,
                icon: Icons.search_off,
                title: l.noResultsFound,
                body: l.emptyBody,
                actionLabel: l.returnHome,
                onAction: () => context.go(Routes.home),
              ),
            (CollectionStatus.error, _) => FeedbackView(
                type: FeedbackViewType.error,
                body: l.failureLoad,
                onAction: context.read<CollectionCubit>().reload,
              ),
            (_, CollectionDetail(:final products)) when products.isEmpty =>
              FeedbackView(
                type: FeedbackViewType.empty,
                icon: Icons.collections_bookmark_outlined,
                title: l.collections,
                body: l.collectionEmpty,
              ),
            (_, CollectionDetail(:final products)) => LayoutBuilder(
                builder: (context, constraints) => GridView.builder(
                  padding: const EdgeInsetsDirectional.all(16),
                  gridDelegate:
                      productGridDelegateForWidth(constraints.maxWidth),
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    return StitchProductGridCard(
                      product: product,
                      onTap: () => context.push(Routes.product(product.id)),
                    );
                  },
                ),
              ),
            _ => const SizedBox.shrink(),
          },
        );
      },
    );
  }
}
