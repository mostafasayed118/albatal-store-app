import 'package:flutter/material.dart';

import '../../../../../shared/theme/app_colors.dart';

/// Circular overlay icon button on the product image grid
/// (move up/down, delete). Extracted from `admin_image_manager_page.dart`.
final class AdminImageIconBtn extends StatelessWidget {
  const AdminImageIconBtn({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
  });
  final IconData icon;
  final VoidCallback? onTap;

  /// Doubles as the accessible name for a bare icon overlay.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: AppColors.scrim,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 16, color: AppColors.white),
        ),
      ),
    );
    final label = tooltip;
    return label == null ? button : Tooltip(message: label, child: button);
  }
}
