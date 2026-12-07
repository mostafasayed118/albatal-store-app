import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../../shared/extensions/build_context_x.dart';
import '../../../../../shared/routing/app_routes.dart';
import '../../../domain/repositories/collections_port.dart';
import '../../cubit/home_collections_cubit.dart';
import '../related_card.dart';

/// Home rails for active collections (migration 092).
///
/// One horizontal strip per active collection, already ordered by the
/// server. Auxiliary content: a failed or empty fetch renders nothing
/// rather than taking over the home page with an error block. The widget
/// only observes [HomeCollectionsCubit]; loading and failure policy live
/// in the cubit.
final class HomeCollectionRails extends StatefulWidget {
  const HomeCollectionRails({super.key, required this.repository});

  final CollectionsPort repository;

  @override
  State<HomeCollectionRails> createState() => _HomeCollectionRailsState();
}

class _HomeCollectionRailsState extends State<HomeCollectionRails> {
  late final HomeCollectionsCubit _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = HomeCollectionsCubit(widget.repository)..load();
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<HomeCollectionsCubit, HomeCollectionsState>(
      bloc: _cubit,
      builder: (context, state) {
        if (state.collections.isEmpty) return const SizedBox.shrink();
        final l = context.l10n;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final detail in state.collections) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      detail.collection.name,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push(
                      Routes.collection(detail.collection.id),
                    ),
                    child: Text(l.viewCollection),
                  ),
                ],
              ),
              SizedBox(
                height: RelatedCard.heightFor(context),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: detail.products.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final product = detail.products[index];
                    return RelatedCard(
                      product: product,
                      onTap: () => context.push(Routes.product(product.id)),
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),
            ],
          ],
        );
      },
    );
  }
}
