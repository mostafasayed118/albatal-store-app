import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/product.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/notification_service.dart';
import '../../../../shared/theme/grid_delegate.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../cubit/catalog_cubit.dart';
import '../cubit/wishlist_cubit.dart';
import '../widgets/wishlist_tile.dart';

class WishlistPage extends StatefulWidget {
  const WishlistPage({super.key, this.notificationService});

  /// §5: back-in-stock notifications, resolved at the composition root.
  /// Null (pre-DI widget tests) degrades to [NoOpNotificationService].
  final NotificationService? notificationService;

  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  StreamSubscription<Product>? _restockSub;

  @override
  void initState() {
    super.initState();
    // Task #5 (client-side slice): the cubit reports observed
    // out-of-stock -> in-stock transitions for watched products; the
    // page owns localization + the local notification dispatch. A
    // server-side Supabase trigger is the follow-up, out of scope here.
    _restockSub =
        context.read<WishlistCubit>().restockAlerts.listen(_onRestock);
    // One initial attempt for the ordering where ids AND catalog are
    // already loaded before this page mounts (no change event will fire
    // afterwards to trigger the listeners below).
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_tryResolve()));
  }

  /// Resolves wishlist ids → products OUTSIDE the builder (audit
  /// 2026-09-21 LOW: mutating cubits from build() made the page's
  /// correctness depend on an Equatable no-op emission). Fires on mount,
  /// when ids arrive, and whenever the catalog's product identity
  /// changes — the three orderings in which either side loads first.
  Future<void> _tryResolve() async {
    if (!mounted) return;
    final wishlist = context.read<WishlistCubit>().state;
    // P2-2: resolve whenever there are ids, not only while the product
    // list is empty. A newly saved item must appear without leaving the
    // page, and resolveProducts is now no-churn when nothing changed.
    if (wishlist.ids.isNotEmpty) {
      final catalog = context.read<CatalogCubit>();
      await context.read<WishlistCubit>().resolveProducts(
            catalog.state.allProducts,
            fetchByIds: catalog.fetchProductsByIds,
          );
    }
  }

  void _onRestock(Product product) {
    if (!mounted) return;
    final l = context.l10n;
    final notifications =
        widget.notificationService ?? const NoOpNotificationService();
    unawaited(notifications.showBackInStockNotification(
      title: l.backInStockTitle,
      body: l.backInStockBody(product.name),
    ));
  }

  @override
  void dispose() {
    _restockSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocListener<CatalogCubit, CatalogState>(
      listenWhen: (previous, current) =>
          !identical(previous.allProducts, current.allProducts),
      listener: (context, _) => unawaited(_tryResolve()),
      child: BlocListener<WishlistCubit, WishlistState>(
        listenWhen: (previous, current) =>
            previous.status != current.status ||
            previous.ids != current.ids ||
            !identical(previous.products, current.products),
        listener: (context, ws) {
          // A persist failure keeps the resolved list on screen (the
          // builder below renders it); surface it as a localized snackbar
          // instead of the old write-only errorMessage field
          // (audit 2026-09-21).
          if (ws.status == WishlistStatus.error && ws.products.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(l.failureSave),
            ));
          }
          unawaited(_tryResolve());
        },
        child: Scaffold(
          appBar: AppBar(title: Text(l.wishlist)),
          body: Column(
            children: [
              const _GuestSyncOffer(),
              Expanded(
                child: BlocBuilder<WishlistCubit, WishlistState>(
                  // errorMessage is deliberately absent: it is diagnosis-only, so
                  // its changes must not rebuild the grid (audit 2026-09-21).
                  buildWhen: (previous, current) =>
                      previous.status != current.status ||
                      previous.products != current.products ||
                      previous.alertIds != current.alertIds,
                  builder: (context, ws) {
                    // A failed load must not read as "nothing saved yet" (audit
                    // 2026-09-21): consume [WishlistStatus.error] before the
                    // empty branch and offer a retry.
                    if (ws.status == WishlistStatus.error &&
                        ws.products.isEmpty) {
                      return FeedbackView(
                        type: FeedbackViewType.error,
                        onAction: () =>
                            context.read<WishlistCubit>().restore(force: true),
                      );
                    }
                    // A refresh in flight with nothing resolved yet must not read
                    // as "nothing saved yet" (live-found 2026-10-24).
                    if (ws.status == WishlistStatus.loading &&
                        ws.products.isEmpty) {
                      return const FeedbackView(type: FeedbackViewType.loading);
                    }
                    if (ws.products.isEmpty) {
                      return FeedbackView(
                        type: FeedbackViewType.empty,
                        // A heart reads as "nothing saved yet" — clearer than a
                        // warehouse/stock glyph for a wishlist. Wishlist-specific
                        // copy (UX-045) replaces the generic "no items found".
                        icon: Icons.favorite_border,
                        title: l.wishlistEmptyTitle,
                        body: l.wishlistEmptyBody,
                        actionLabel: l.exploreCategories,
                        onAction: () => context.go(Routes.categories),
                      );
                    }
                    return LayoutBuilder(
                      builder: (context, constraints) => GridView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: ws.products.length,
                        // Taller cells than the shared product grid: this tile
                        // carries a square image, a text block and a CTA. Scale the
                        // cell with the user's font size so the image keeps its slot
                        // instead of being squeezed to nothing.
                        gridDelegate: productGridDelegateForWidth(
                          constraints.maxWidth,
                          textScale: MediaQuery.textScalerOf(context).scale(1),
                          baseAspectRatio: .58,
                        ),
                        itemBuilder: (_, i) =>
                            WishlistTile(product: ws.products[i]),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Optional guest sync offer (P2-34, owner decision 2026-12-10): guests
/// browse their local wishlist freely; this bar merely offers sign-in so
/// the list syncs across devices — it never gates the page. Fail-soft
/// like `DetailsPage._viewerTierOf`: pre-DI widget tests without an
/// AuthCubit above the tree render nothing.
class _GuestSyncOffer extends StatelessWidget {
  const _GuestSyncOffer();

  @override
  Widget build(BuildContext context) {
    AuthCubit? authCubit;
    try {
      authCubit = context.read<AuthCubit>();
    } catch (_) {
      return const SizedBox.shrink();
    }
    return BlocBuilder<AuthCubit, AuthState>(
      bloc: authCubit,
      buildWhen: (previous, current) =>
          previous.isAuthenticated != current.isAuthenticated,
      builder: (context, state) {
        if (state.isAuthenticated) return const SizedBox.shrink();
        final l = context.l10n;
        final scheme = Theme.of(context).colorScheme;
        return Container(
          width: double.infinity,
          color: scheme.secondaryContainer,
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l.wishlistSignInSyncPrompt,
                  style: TextStyle(color: scheme.onSecondaryContainer),
                ),
              ),
              TextButton(
                onPressed: () => context.push(
                  Uri(
                    path: Routes.signIn,
                    queryParameters: const {'redirect': Routes.wishlist},
                  ).toString(),
                ),
                child: Text(l.signIn),
              ),
            ],
          ),
        );
      },
    );
  }
}
