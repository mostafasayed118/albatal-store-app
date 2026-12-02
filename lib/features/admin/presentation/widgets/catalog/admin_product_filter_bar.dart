import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../generated/l10n/app_localizations.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../cubit/admin_products_cubit.dart';

String adminProductStatusLabel(
  AppLocalizations l,
  AdminProductStatusFilter filter,
) =>
    switch (filter) {
      AdminProductStatusFilter.all => l.adminAll,
      AdminProductStatusFilter.published => l.adminPublished,
      AdminProductStatusFilter.draft => l.adminDraft,
    };

String adminProductSortLabel(AppLocalizations l, AdminProductSort sort) =>
    switch (sort) {
      AdminProductSort.asLoaded => l.adminSortDefault,
      AdminProductSort.nameAZ => l.sortNameAZ,
      AdminProductSort.priceHighToLow => l.sortPriceHighToLow,
      AdminProductSort.priceLowToHigh => l.sortPriceLowToHigh,
    };

/// Search + publish-state + sort controls above the product manage list.
///
/// All three are view filters over the list the cubit already loaded; the
/// sort orders are limited to fields the read model actually carries.
final class AdminProductFilterBar extends StatefulWidget {
  const AdminProductFilterBar({super.key, required this.state});

  final AdminProductsState state;

  @override
  State<AdminProductFilterBar> createState() => _AdminProductFilterBarState();
}

class _AdminProductFilterBarState extends State<AdminProductFilterBar> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    // The reload path replaces this bar with the spinner while the cubit
    // keeps `search`; seeding the field makes the active filter visible.
    _controller = TextEditingController(text: widget.state.search);
  }

  @override
  void didUpdateWidget(covariant AdminProductFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final query = widget.state.search;
    if (_controller.text != query) {
      _controller.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final cubit = context.read<AdminProductsCubit>();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('adminProductSearch'),
            controller: _controller,
            onChanged: cubit.setSearch,
            decoration: InputDecoration(
              hintText: l.adminSearchProducts,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PopupMenuButton<AdminProductStatusFilter>(
                key: const ValueKey('adminProductStatusFilter'),
                tooltip: l.filter,
                onSelected: cubit.setStatusFilter,
                itemBuilder: (_) => [
                  for (final filter in AdminProductStatusFilter.values)
                    PopupMenuItem(
                      value: filter,
                      child: Text(adminProductStatusLabel(l, filter)),
                    ),
                ],
                child: _FilterPill(
                  icon: Icons.filter_alt_outlined,
                  label: adminProductStatusLabel(l, widget.state.statusFilter),
                  scheme: scheme,
                ),
              ),
              PopupMenuButton<AdminProductSort>(
                key: const ValueKey('adminProductSort'),
                tooltip: l.sortProducts,
                onSelected: cubit.setSort,
                itemBuilder: (_) => [
                  for (final sort in AdminProductSort.values)
                    PopupMenuItem(
                      value: sort,
                      child: Text(adminProductSortLabel(l, sort)),
                    ),
                ],
                child: _FilterPill(
                  icon: Icons.swap_vert,
                  label: adminProductSortLabel(l, widget.state.sort),
                  scheme: scheme,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

final class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.icon,
    required this.label,
    required this.scheme,
  });

  final IconData icon;
  final String label;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
