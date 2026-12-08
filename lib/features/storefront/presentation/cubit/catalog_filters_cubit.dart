import 'package:bloc/bloc.dart';

import '../../../../core/entities/money.dart';
import '../../domain/entities/catalog_filters.dart';
import 'catalog_filter_controller.dart';

/// Why a [CatalogFiltersCubit] value changed.
///
/// [CatalogCubit] mirrors filter values into its render state
/// ([CatalogState.filters]) and needs the reason to keep the emission shape
/// of each legacy setter: a draft change emits filters only, an apply also
/// clears stale facets, and a clear also cancels the pending search debounce.
enum CatalogFilterChange { draft, apply, clear }

/// Owner of the catalog filter draft (extracted from `CatalogCubit`).
///
/// Pure presentation state: no repository, no I/O, no debounce. Every setter
/// delegates the [CatalogFilters] computation to [CatalogFilterController]
/// and emits exactly one value (an unchanged value emits nothing, matching
/// the old `emit(state.copyWith(filters: ...))` equality short-circuit).
///
/// The optional [onChanged] hook lets a composing cubit (CatalogCubit)
/// project the value into its own state synchronously; tests and standalone
/// uses omit it and observe this cubit's stream directly.
final class CatalogFiltersCubit extends Cubit<CatalogFilters> {
  CatalogFiltersCubit({
    CatalogFilters initial = const CatalogFilters(),
    void Function(CatalogFilters filters, CatalogFilterChange change)?
        onChanged,
  })  : _onChanged = onChanged,
        super(initial);

  final void Function(CatalogFilters filters, CatalogFilterChange change)?
      _onChanged;

  /// Pure filter computation (Task 5.10). No state, no emits, no I/O.
  final CatalogFilterController _controller = const CatalogFilterController();

  void _update(CatalogFilters next, CatalogFilterChange change) {
    if (next == state) return;
    emit(next);
    _onChanged?.call(next, change);
  }

  void select(String category) => _update(
      _controller.withCategory(state, category), CatalogFilterChange.draft);

  void selectSort(CatalogSort sort) =>
      _update(_controller.withSort(state, sort), CatalogFilterChange.draft);

  void setColorFilter(String color) => _update(
      _controller.withColorFilter(state, color), CatalogFilterChange.draft);

  void setPriceRange(Money min, Money max) => _update(
      _controller.withPriceRange(state, min, max), CatalogFilterChange.draft);

  /// Attribute-finder facets (Batch 3 #4). Draft setters; the filter sheet
  /// commits the whole set once through [apply].
  void setFabricWeight(FabricWeight weight) => _update(
      _controller.withFabricWeight(state, weight), CatalogFilterChange.draft);

  void setFabricWidth(FabricWidth width) => _update(
      _controller.withFabricWidth(state, width), CatalogFilterChange.draft);

  void setFabricKeyword(String keyword) => _update(
      _controller.withFabricKeyword(state, keyword), CatalogFilterChange.draft);

  void setInStockOnly(bool value) => _update(
      _controller.withInStockOnly(state, value), CatalogFilterChange.draft);

  void setSellByLengthOnly(bool value) => _update(
      _controller.withSellByLengthOnly(state, value),
      CatalogFilterChange.draft);

  void setMinRating(double value) => _update(
      _controller.withMinRating(state, value), CatalogFilterChange.draft);

  void clearFabricFilters() => _update(
      _controller.clearedFabricFilters(state), CatalogFilterChange.draft);

  /// Remnants only (Batch 3 #3).
  void setRemnantsOnly(bool value) => _update(
      _controller.withRemnantsOnly(state, value), CatalogFilterChange.draft);

  /// Raw query is preserved exactly; trimming stays in the caller that also
  /// owns recents and the debounce.
  void setQuery(String query) =>
      _update(_controller.withQuery(state, query), CatalogFilterChange.draft);

  /// Commits a full filter set (the filter sheet's single Apply).
  void apply(CatalogFilters filters) =>
      _update(filters, CatalogFilterChange.apply);

  /// Draft reset. Pages that need a server reload apply afterwards.
  void clearFilters() =>
      _update(_controller.cleared(), CatalogFilterChange.clear);
}
