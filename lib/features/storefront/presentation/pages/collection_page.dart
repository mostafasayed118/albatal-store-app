import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/stitch/stitch_product_grid_card.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/theme/grid_delegate.dart';
import '../../domain/repositories/collections_port.dart';

/// Storefront collection page (migration 092): member products in the
/// order the admin saved them.
class CollectionPage extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.collectionId,
    required this.repository,
  });

  final String collectionId;
  final CollectionsPort repository;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  CollectionDetail? _detail;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final result = await widget.repository.fetchCollection(widget.collectionId);
    if (!mounted) return;
    switch (result) {
      case Success(:final value):
        setState(() {
          _detail = value;
          _loading = false;
        });
      case Failure():
        setState(() {
          _loading = false;
          _failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.collection.name ?? l.collections),
      ),
      body: switch ((_loading, _failed, detail)) {
        (true, _, _) => const FeedbackView(type: FeedbackViewType.loading),
        (_, true, _) => FeedbackView(
            type: FeedbackViewType.error,
            body: l.failureLoad,
            onAction: _load,
          ),
        (_, _, CollectionDetail(:final products)) when products.isEmpty =>
          FeedbackView(
            type: FeedbackViewType.empty,
            icon: Icons.collections_bookmark_outlined,
            title: l.collections,
            body: l.collectionEmpty,
          ),
        (_, _, CollectionDetail(:final products)) => LayoutBuilder(
            builder: (context, constraints) => GridView.builder(
              padding: const EdgeInsetsDirectional.all(16),
              gridDelegate: productGridDelegateForWidth(constraints.maxWidth),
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
  }
}
