import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/entities/collection.dart';
import '../../../../../core/error/result.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../../../../shared/routing/app_routes.dart';
import '../../../domain/repositories/collections_port.dart';
import '../related_card.dart';

/// Home rails for active collections (migration 092).
///
/// One horizontal strip per active collection, already ordered by the
/// server. Auxiliary content: a failed or empty fetch renders nothing
/// rather than taking over the home page with an error block.
final class HomeCollectionRails extends StatefulWidget {
  const HomeCollectionRails({super.key, required this.repository});

  final CollectionsPort repository;

  @override
  State<HomeCollectionRails> createState() => _HomeCollectionRailsState();
}

class _HomeCollectionRailsState extends State<HomeCollectionRails> {
  List<CollectionDetail> _collections = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await widget.repository.fetchActiveCollections();
    if (!mounted) return;
    switch (result) {
      case Success(:final value):
        setState(() {
          _collections =
              value.where((detail) => detail.products.isNotEmpty).toList();
        });
      case Failure():
        // Auxiliary rail: keep the home page intact on failure.
        setState(() => _collections = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_collections.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final detail in _collections) ...[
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
              separatorBuilder: (context, index) => const SizedBox(width: 12),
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
  }
}
