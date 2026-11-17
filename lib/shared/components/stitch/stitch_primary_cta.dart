import 'package:flutter/material.dart';

import '../../extensions/build_context_x.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Stitch gold-metallic primary CTA (frames 06–09, 17, 19): 135° gold
/// gradient on a 16dp radius with a trailing arrow.
///
/// Kept as a `FilledButton` under the decoration so existing
/// `widgetWithText(FilledButton, …)` contracts keep working.
class StitchPrimaryCta extends StatelessWidget {
  const StitchPrimaryCta({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.showArrow = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('stitchPrimaryCta'),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.secondaryContainer,
            AppColors.gold,
            AppColors.goldDeep,
            AppColors.secondary,
          ],
        ),
        borderRadius: AppTheme.cardRadius,
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.transparent,
          disabledBackgroundColor: AppColors.transparent,
          foregroundColor: AppColors.onPrimary,
          shape: const RoundedRectangleBorder(
            borderRadius: AppTheme.cardRadius,
          ),
        ),
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(label, overflow: TextOverflow.ellipsis),
                  ),
                  if (showArrow) ...[
                    const SizedBox(width: 8),
                    Icon(context.directionalForwardIcon),
                  ],
                ],
              ),
      ),
    );
  }
}
