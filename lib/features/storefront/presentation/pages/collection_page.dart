import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/collection.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/stitch/stitch_product_grid_card.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/theme/grid_delegate.dart';
import '../cubit/cart_cubit.dart';
import '../cubit/collection_cubit.dart';
import '../cubit/wishlist_cubit.dart';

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
                    // P2-06: same wishlist heart + quick-add as the
                    // catalog/home cards. Fail-soft (pre-DI tests mount
                    // the page with only a CollectionCubit): a missing
                    // cubit hides its action instead of throwing.
                    WishlistCubit? wishlistCubit;
                    try {
                      wishlistCubit = context.read<WishlistCubit>();
                    } catch (_) {
                      wishlistCubit = null;
                    }
                    CartCubit? cartCubit;
                    try {
                      cartCubit = context.read<CartCubit>();
                    } catch (_) {
                      cartCubit = null;
                    }
                    Widget buildCard(bool isWishlisted) =>
                        StitchProductGridCard(
                          product: product,
                          onTap: () => context.push(Routes.product(product.id)),
                          onWishlist: wishlistCubit == null
                              ? null
                              : () {
                                  wishlistCubit!.toggle(product.id);
                                },
                          isWishlisted: isWishlisted,
                          onAddToCart: cartCubit == null
                              ? null
                              : () {
                                  cartCubit!.add(product);
                                  showConfirmation(context, l.addedToCart);
                                },
                        );
                    if (wishlistCubit == null) return buildCard(false);
                    return BlocSelector<WishlistCubit, WishlistState, bool>(
                      bloc: wishlistCubit,
                      selector: (wishlist) => wishlist.ids.contains(product.id),
                      builder: (_, isWishlisted) => buildCard(isWishlisted),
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
