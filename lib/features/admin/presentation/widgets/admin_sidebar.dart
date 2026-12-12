import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';

/// Desktop navigation rail for the admin suite.
///
/// Mirrors the persistent sidebar in the Stitch admin frames (31-46):
/// grouped destinations, the current section marked, and the brand block on
/// top. Rendering is width-gated by [AdminShell]; phones keep the existing
/// hub-of-tiles navigation, so no route changes here.
final class AdminSidebar extends StatelessWidget {
  const AdminSidebar({super.key, required this.location, this.onNavigate});

  /// Fixed rail width in logical pixels (the frame's sidebar column).
  static const double width = 264;

  /// Path currently shown by the router, used to mark the active section.
  final String location;

  /// Test seam. Production navigation goes through [GoRouter].
  final ValueChanged<String>? onNavigate;

  /// Whether [route] owns [location]. `/admin` is exact (it would otherwise
  /// prefix every admin path); the rest also match their child routes so
  /// `/admin/orders/o-1` keeps Orders selected.
  static bool isSelected(String location, String route) {
    if (route == Routes.admin) return location == Routes.admin;
    return location == route || location.startsWith('$route/');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sections = <(String, List<(IconData, String, String)>)>[
      (
        l.adminNavOverview,
        [
          (Icons.space_dashboard_outlined, l.adminDashboard, Routes.admin),
          (Icons.query_stats, l.salesDashboard, Routes.adminSales),
        ]
      ),
      (
        l.adminNavOperations,
        [
          (Icons.receipt_long_outlined, l.orderQueue, Routes.adminOrders),
          (
            Icons.account_balance_wallet_outlined,
            l.adminInstapayTitle,
            Routes.adminInstapay
          ),
          (
            Icons.payments_outlined,
            l.adminRefundReviewsTitle,
            Routes.adminRefundReviews
          ),
          (Icons.inventory_2_outlined, l.inventory, Routes.adminInventory),
        ]
      ),
      (
        l.adminNavCatalog,
        [
          (Icons.menu_book_outlined, l.catalog, Routes.adminCatalog),
          (Icons.checkroom, l.products, Routes.adminProducts),
          (Icons.category_outlined, l.categories, Routes.adminCategories),
          (
            Icons.collections_bookmark_outlined,
            l.adminCollections,
            Routes.adminCollections
          ),
        ]
      ),
      (
        l.adminNavPromotions,
        [
          (Icons.sell_outlined, l.adminCoupons, Routes.adminCoupons),
          (
            Icons.price_change_outlined,
            l.adminWholesalePrices,
            Routes.adminWholesalePrices
          ),
        ]
      ),
      (
        l.adminNavPeople,
        [
          (Icons.group_outlined, l.adminCustomers, Routes.adminCustomers),
          (Icons.star_outline, l.reviewModeration, Routes.adminReviews),
        ]
      ),
    ];

    return SizedBox(
      width: width,
      child: Material(
        color: scheme.surfaceContainerLow,
        child: SafeArea(
          right: false,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.brandName,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l.adminSuite,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              for (final (title, items) in sections) ...[
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 4),
                  child: Text(
                    title,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                for (final (icon, label, route) in items)
                  _AdminNavTile(
                    icon: icon,
                    label: label,
                    route: route,
                    location: location,
                    selected: isSelected(location, route),
                    onNavigate: onNavigate,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final class _AdminNavTile extends StatelessWidget {
  const _AdminNavTile({
    required this.icon,
    required this.label,
    required this.route,
    required this.location,
    required this.selected,
    this.onNavigate,
  });

  final IconData icon;
  final String label;
  final String route;

  /// Current path — the tap guard is exact-path only, so a tile highlighted
  /// by one of its child routes still navigates back to its own list.
  final String location;
  final bool selected;
  final ValueChanged<String>? onNavigate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      key: ValueKey('adminNav_$route'),
      dense: true,
      selected: selected,
      selectedColor: scheme.primary,
      selectedTileColor: scheme.primary.withValues(alpha: .10),
      contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
      leading: Icon(icon, size: 20),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      // Re-selecting the exact destination is a no-op instead of a redundant
      // `go`. Child routes (order detail, product editor) keep the tile
      // tappable so it can return to the section's own list.
      onTap: location == route ? null : () => (onNavigate ?? context.go)(route),
    );
  }
}
