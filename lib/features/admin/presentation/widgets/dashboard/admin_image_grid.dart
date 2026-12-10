import 'package:flutter/material.dart';

import '../../../../../shared/components/app_image.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../../../../shared/services/logger.dart';
import '../../../../../shared/services/storage_service.dart';
import 'admin_image_icon_btn.dart';

/// Grid of product images with reorder/delete overlays.
///
/// Extracted from `admin_image_manager_page.dart` (private `_ImageGrid`).
class AdminImageGrid extends StatelessWidget {
  const AdminImageGrid({
    super.key,
    required this.paths,
    required this.storage,
    required this.onMove,
    required this.onDelete,
    this.alts = const {},
    this.onSetPrimary,
    this.onEditAlt,
  });
  final List<String> paths;
  final StorageService storage;
  final void Function(int from, int to) onMove;
  final void Function(int index) onDelete;

  /// Alt text keyed by storage path — a reorder must not move a caption.
  final Map<String, String> alts;

  /// Promote the tile at this index to primary. Null hides the action
  /// (tests and the upload flow that do not own a caption editor).
  final void Function(int index)? onSetPrimary;
  final void Function(int index)? onEditAlt;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Fixed 2 columns produced ~500px tiles on tablet/desktop.
        final width = constraints.maxWidth;
        final crossAxisCount = width >= 1200
            ? 5
            : width >= 900
                ? 4
                : width >= 600
                    ? 3
                    : 2;
        // P2-32: resolve every tile URL once, before the lazy grid —
        // itemBuilder runs per scroll visit and used to repeat the
        // lookup (and its try/catch + logging) for the same path.
        // Ask for the budget the tile decodes at (see the AppImage
        // below): this page was the last surface still pulling the
        // full upload (audit P0-4). Falls back to the stored path when
        // the client is not available.
        final urls = paths.map((path) {
          try {
            return storage.getProductImageUrlForWidth(
              path,
              StorageService.gridImageWidth,
            );
          } catch (e) {
            // Logged: the tile silently falls back to the full upload
            // otherwise (Batch 2 polish).
            Log.w('admin grid render URL failed; using stored path.', error: e);
            return path;
          }
        }).toList(growable: false);
        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1,
          ),
          itemCount: paths.length,
          itemBuilder: (ctx, i) {
            final path = paths[i];
            final alt = alts[path];
            final url = urls[i];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Bounded at BOTH ends: the url above requests a 420 render
                  // and this decodes at 420, so a grid cell never touches the
                  // full-resolution bitmap (audit 2026-09-13 perf, P0-4).
                  AppImage(
                    source: url,
                    fit: BoxFit.cover,
                    cacheWidth: 420,
                    cacheHeight: 420,
                    placeholder: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.image, size: 40),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 8),
                          child: Text(
                            path.split('/').last,
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i == 0)
                    // Physical left: the reorder/delete controls sit at
                    // physical right in both directions, so a directional
                    // anchor would collide with them in RTL.
                    Positioned(
                      top: 4,
                      left: 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          child: Text(
                            context.l10n.adminImagePrimary,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color:
                                      Theme.of(context).colorScheme.onPrimary,
                                ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AdminImageIconBtn(
                          icon: Icons.arrow_upward,
                          onTap: i == 0 ? null : () => onMove(i, i - 1),
                        ),
                        AdminImageIconBtn(
                          icon: Icons.arrow_downward,
                          onTap: i == paths.length - 1
                              ? null
                              : () => onMove(i, i + 1),
                        ),
                        AdminImageIconBtn(
                          icon: Icons.delete,
                          onTap: () => onDelete(i),
                        ),
                      ],
                    ),
                  ),
                  if (onSetPrimary != null || onEditAlt != null)
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (onSetPrimary != null && i != 0)
                            AdminImageIconBtn(
                              icon: Icons.star_border,
                              tooltip: context.l10n.adminImageSetPrimary,
                              onTap: () => onSetPrimary!(i),
                            ),
                          if (onEditAlt != null)
                            AdminImageIconBtn(
                              icon: Icons.text_fields,
                              tooltip: alt ?? context.l10n.adminImageAltTitle,
                              onTap: () => onEditAlt!(i),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
