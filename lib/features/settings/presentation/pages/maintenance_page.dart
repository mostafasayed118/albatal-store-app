import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../shared/components/scrollable_center.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/theme/app_colors.dart';

/// Listing id used only when the platform package name cannot be
/// read (tests, desktop) — the running app's own id is authoritative.
const _fallbackPackageId = 'com.albatal.elite';

/// Play Store listing URL for [packageId] (P2-59). Top-level so the
/// URL shape is unit-testable without a platform channel. An empty id
/// (a platform channel that answered with nothing) falls back instead
/// of producing a listing URL with an empty id parameter.
Uri playStoreListingUri(String packageId) => Uri.parse(
    'https://play.google.com/store/apps/details?id=${packageId.isEmpty ? _fallbackPackageId : packageId}');

/// Full-screen service/forced-update gate (feature-batch §13). Shown
/// when remote config flips maintenance mode, or the running version is
/// below the configured minimum. Renders without any service reaching
/// it, so it still shows when the rest of the app cannot boot.
class MaintenancePage extends StatelessWidget {
  const MaintenancePage({super.key, this.isUpdate = false});

  /// True when shown for a forced update rather than maintenance.
  final bool isUpdate;

  Future<void> _openStore() async {
    // P2-59: resolve the running app's package id at tap time instead
    // of baking a listing package string into the page. A missing
    // platform channel (tests/desktop) keeps the fallback.
    var packageId = _fallbackPackageId;
    try {
      packageId = (await PackageInfo.fromPlatform()).packageName;
    } on Exception {
      // Fallback above stays in effect.
    }
    await launchUrl(playStoreListingUri(packageId),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: ScrollableCenter(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isUpdate ? Icons.system_update_outlined : Icons.engineering,
              size: 64,
              color: AppColors.primary,
            ),
            const SizedBox(height: 16),
            Text(
              isUpdate ? l.updateRequiredTitle : l.maintenanceTitle,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isUpdate ? l.updateRequiredBody : l.maintenanceBody,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (isUpdate &&
                defaultTargetPlatform == TargetPlatform.android) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _openStore,
                icon: const Icon(Icons.open_in_new),
                label: Text(l.update),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
