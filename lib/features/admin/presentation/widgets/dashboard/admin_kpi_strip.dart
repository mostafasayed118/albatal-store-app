import 'package:flutter/material.dart';

import 'admin_stat_card.dart';

/// One number in an [AdminKpiStrip].
final class AdminKpi {
  const AdminKpi({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

/// Responsive row of [AdminStatCard]s above an admin working surface.
///
/// Every caller computes its numbers from data the screen already loaded,
/// so the strip never implies a metric the app cannot actually measure.
final class AdminKpiStrip extends StatelessWidget {
  const AdminKpiStrip({super.key, required this.items});

  final List<AdminKpi> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 900 ? 3 : (width >= 600 ? 2 : 1);
        final cardWidth = (width - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final item in items)
              SizedBox(
                width: cardWidth,
                child: AdminStatCard(
                  title: item.label,
                  value: item.value,
                  icon: item.icon,
                  color: item.color,
                ),
              ),
          ],
        );
      },
    );
  }
}
