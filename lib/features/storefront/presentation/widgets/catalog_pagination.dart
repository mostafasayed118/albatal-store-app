import 'package:flutter/material.dart';

import '../../../../shared/extensions/build_context_x.dart';

/// Numbered catalog pagination matching the Stitch frame: 1, 2, 3, Next.
/// There is deliberately no Previous control.
class CatalogPagination extends StatelessWidget {
  const CatalogPagination({
    super.key,
    required this.pageIndex,
    required this.totalPages,
    required this.onPage,
  });

  final int pageIndex;
  final int totalPages;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final pages = <int>[];
    for (var i = 0; i < totalPages && i < 3; i++) {
      pages.add(i);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final page in pages) ...[
            SizedBox(
              width: 40,
              child: OutlinedButton(
                key: ValueKey('catalogPage_$page'),
                onPressed: page == pageIndex ? null : () => onPage(page),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: scheme.outlineVariant),
                  padding: EdgeInsets.zero,
                ),
                child: Text('${page + 1}'),
              ),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 72,
            child: OutlinedButton(
              key: const ValueKey('catalogNextPage'),
              onPressed: pageIndex + 1 >= totalPages
                  ? null
                  : () => onPage(pageIndex + 1),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: Text(l.nextPage),
            ),
          ),
        ],
      ),
    );
  }
}
