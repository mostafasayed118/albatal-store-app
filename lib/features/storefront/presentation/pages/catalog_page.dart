import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/entities/money.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/components/stitch/stitch_category_chips.dart';
import '../../../../shared/components/stitch/stitch_product_grid_card.dart';
import '../../../../shared/components/stitch/stitch_search_bar.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/theme/grid_delegate.dart';
import '../../domain/entities/catalog_filters.dart';
import '../catalog_status_guard.dart';
import '../cubit/cart_cubit.dart';
import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_search_suggestions_cubit.dart';
import '../cubit/recent_searches_cubit.dart';
import '../cubit/wishlist_cubit.dart';
import '../widgets/active_filters_bar.dart';
import '../widgets/catalog_empty_state.dart';
import '../widgets/catalog_pagination.dart';
import '../widgets/catalog_sort_bar.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/search_suggestions_bar.dart';
import 'home_page.dart' show homeBuildWhen;

/// Full catalog page with Stitch pill search + 2-col .68 grid via
/// [productGridDelegateForWidth].
class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key, this.initialQuery});
  final String? initialQuery;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.initialQuery ?? '');
    // Screen 12 uses the frame's 12-result page size. HomePage keeps the
    // cubit's 24 default because it never calls setPageSize.
    context.read<CatalogCubit>().setPageSize(12);
    if (widget.initialQuery != null && widget.initialQuery!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final catalog = context.read<CatalogCubit>();
          catalog.updateQuery(widget.initialQuery!);
          catalog.suggestions.updateQuery(widget.initialQuery!);
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // RecentSearchesCubit is app-scoped (provided in AlBatalApp).
    return Scaffold(
      appBar: AppBar(
        title: Text(l.categories),
        actions: [
          // Selector on the derived badge count only: countdown ticks
          // never emit state (audit P3) and identical filter counts
          // dedupe, so this button stays idle.
          BlocSelector<CatalogCubit, CatalogState, int>(
            selector: _activeFilterCount,
            builder: (context, activeCount) {
              return IconButton(
                tooltip: l.filters,
                onPressed: () => _showFilterSheet(
                  context,
                  context.read<CatalogCubit>().state,
                ),
                icon: activeCount > 0
                    ? Badge(
                        label: Text('$activeCount',
                            style: const TextStyle(fontSize: 10)),
                        child: const Icon(Icons.tune),
                      )
                    : const Icon(Icons.tune),
              );
            },
          ),
        ],
      ),
      body: BlocBuilder<CatalogCubit, CatalogState>(
        // Shared with HomePage: countdown ticks flow on the cubit's
        // flashCountdown stream and never emit state (audit P3).
        buildWhen: homeBuildWhen,
        builder: (context, state) {
          final catalog = context.read<CatalogCubit>();
          // loading/offline/error guards — shared with HomePage since the
          // 2026-09-21 dedupe (byte-identical branching before).
          final guard = catalogStatusGuard(state, catalog);
          if (guard != null) return guard;
          return ResponsiveShell(
            child: LayoutBuilder(
              builder: (context, constraints) => CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: BlocBuilder<CatalogSearchSuggestionsCubit,
                        CatalogSearchSuggestionsState>(
                      bloc: catalog.suggestions,
                      builder: (context, suggestionState) =>
                          BlocBuilder<RecentSearchesCubit, RecentSearchesState>(
                        builder: (context, recents) {
                          final q = state.filters.query;
                          if (q.isEmpty) {
                            if (recents.queries.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return SearchSuggestionsBar(
                              label: l.recentSearches,
                              terms: recents.queries,
                              onPick: (term) {
                                _searchController.text = term;
                                catalog.updateQuery(term);
                                catalog.suggestions.updateQuery(term);
                                context
                                    .read<RecentSearchesCubit>()
                                    .record(term);
                              },
                              onClear: () =>
                                  context.read<RecentSearchesCubit>().clear(),
                            );
                          }
                          final terms = suggestionState.suggestions.isNotEmpty
                              ? suggestionState.suggestions
                              : suggestProductNames(state.allProducts, q);
                          return SearchSuggestionsBar(
                            label: l.searchSuggestions,
                            terms: terms,
                            onPick: (term) {
                              _searchController.text = term;
                              catalog.updateQuery(term);
                              catalog.suggestions.updateQuery(term);
                              context.read<RecentSearchesCubit>().record(term);
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: StitchSearchBar(
                      controller: _searchController,
                      hintText: l.searchFabrics,
                      onChanged: (query) {
                        catalog.updateQuery(query);
                        catalog.suggestions.updateQuery(query);
                      },
                      onSubmitted: (q) {
                        catalog.updateQuery(q);
                        catalog.suggestions.updateQuery(q);
                        context.read<RecentSearchesCubit>().record(q);
                      },
                    ),
                  ),
                  if (state.hasActiveFilters)
                    SliverToBoxAdapter(
                      child: ActiveFiltersBar(
                        state: state,
                        onClearAll: () {
                          _searchController.clear();
                          catalog.applyFilters(const CatalogFilters());
                        },
                      ),
                    ),
                  // Stitch circular chips (secondary filter row) — mirrors Home but
                  // wired to the same CatalogCubit so chip taps filter the visible grid.
                  if (state.categories.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding:
                            const EdgeInsetsDirectional.only(top: 4, bottom: 4),
                        child: StitchCategoryChips(
                          selected: state.filters.category,
                          categories: state.categories,
                          onSelect: (cat) => catalog.applyFilters(
                              state.filters.copyWith(category: cat)),
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: CatalogSortBar(
                      state: state,
                      activeFilterCount: _activeFilterCount(state),
                      onFilterTap: () => _showFilterSheet(context, state),
                    ),
                  ),
                  if (state.visible.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsetsDirectional.all(16),
                      sliver: SliverToBoxAdapter(
                        child: CatalogEmptyState(
                          onClear: () {
                            _searchController.clear();
                            catalog.applyFilters(const CatalogFilters());
                          },
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsetsDirectional.all(16),
                      sliver: SliverGrid(
                        // Single breakpoint source (grid_delegate.dart):
                        // 2-col phones, 3-col ≥700, 4-col ≥1000.
                        gridDelegate: productGridDelegateForWidth(
                          constraints.maxWidth,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final product = state.visible[i];
                            // Per-item wishlist isolation (audit P3): the
                            // heart selector rebuilds one card, not the grid.
                            return BlocSelector<WishlistCubit, WishlistState,
                                bool>(
                              selector: (wishlist) =>
                                  wishlist.ids.contains(product.id),
                              builder: (context, isWishlisted) =>
                                  StitchProductGridCard(
                                product: product,
                                onTap: () {
                                  final router = GoRouter.maybeOf(context);
                                  if (router != null) {
                                    context.push(Routes.product(product.id));
                                  }
                                },
                                onWishlist: () => context
                                    .read<WishlistCubit>()
                                    .toggle(product.id),
                                isWishlisted: isWishlisted,
                                onAddToCart: () {
                                  context.read<CartCubit>().add(product);
                                  showConfirmation(context, l.addedToCart);
                                },
                              ),
                            );
                          },
                          childCount: state.visible.length,
                        ),
                      ),
                    ),
                  if (state.totalPages > 1)
                    SliverToBoxAdapter(
                      child: CatalogPagination(
                        pageIndex: state.pageIndex,
                        totalPages: state.totalPages,
                        onPage: (page) => catalog.loadPage(page),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  int _activeFilterCount(CatalogState state) {
    var count = 0;
    if (state.filters.category != 'All') {
      count++;
    }
    if (state.filters.colorFilter.isNotEmpty) {
      count++;
    }
    if (state.filters.priceMin > Money.zero ||
        state.filters.priceMax < CatalogPriceBounds.unboundedMax) {
      count++;
    }
    if (state.filters.weight != FabricWeight.any) {
      count++;
    }
    if (state.filters.width != FabricWidth.any) {
      count++;
    }
    if (state.filters.fabricKeyword.isNotEmpty) {
      count++;
    }
    if (state.filters.inStockOnly || state.filters.sellByLengthOnly) {
      count++;
    }
    if (state.filters.minRating > 0) {
      count++;
    }
    if (state.filters.remnantsOnly) {
      count++;
    }
    return count;
  }

  void _showFilterSheet(BuildContext context, CatalogState state) {
    final catalog = context.read<CatalogCubit>();
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      builder: (_) => FilterSheet(
        state: state,
        onApply: ({
          required category,
          required color,
          required priceMin,
          required priceMax,
          required weight,
          required width,
          required fabricKeyword,
          required inStockOnly,
          required sellByLengthOnly,
          required minRating,
          required remnantsOnly,
        }) {
          catalog.applyFilters(state.filters.copyWith(
            category: category,
            colorFilter: color,
            priceMin: priceMin,
            priceMax: priceMax,
            weight: weight,
            width: width,
            fabricKeyword: fabricKeyword,
            inStockOnly: inStockOnly,
            sellByLengthOnly: sellByLengthOnly,
            minRating: minRating,
            remnantsOnly: remnantsOnly,
          ));
          // The filtered reload renders page 1 at the top of the list.
        },
      ),
    );
  }
}
