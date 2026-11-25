import '../../../../core/entities/money.dart';
import '../../domain/entities/catalog_filters.dart';

/// Pure filter-value computer extracted from [CatalogCubit] (Task 5.10).
///
/// Responsibility boundary: this controller owns no state, emits nothing,
/// and performs no I/O. [CatalogCubit] remains the single owner and emitter
/// of [CatalogState]; each cubit mutator delegates only the
/// [CatalogFilters] computation here and keeps its exact public signature,
/// emission timing, and side effects. That keeps every observable state
/// transition identical to the pre-extraction implementation and avoids a
/// second source of truth.
final class CatalogFilterController {
  const CatalogFilterController();

  CatalogFilters withCategory(CatalogFilters current, String category) =>
      current.copyWith(category: category);

  CatalogFilters withSort(CatalogFilters current, CatalogSort sort) =>
      current.copyWith(sort: sort);

  /// Toggle semantics preserved: selecting the active colour clears it.
  CatalogFilters withColorFilter(CatalogFilters current, String color) =>
      color == current.colorFilter
          ? current.copyWith(clearColorFilter: true)
          : current.copyWith(colorFilter: color);

  CatalogFilters withPriceRange(
    CatalogFilters current,
    Money min,
    Money max,
  ) =>
      current.copyWith(priceMin: min, priceMax: max);

  CatalogFilters withFabricWeight(
    CatalogFilters current,
    FabricWeight weight,
  ) =>
      current.copyWith(weight: weight);

  CatalogFilters withFabricWidth(
    CatalogFilters current,
    FabricWidth width,
  ) =>
      current.copyWith(width: width);

  CatalogFilters withFabricKeyword(
    CatalogFilters current,
    String keyword,
  ) =>
      current.copyWith(fabricKeyword: keyword);

  CatalogFilters withInStockOnly(CatalogFilters current, bool value) =>
      current.copyWith(inStockOnly: value);

  CatalogFilters withSellByLengthOnly(CatalogFilters current, bool value) =>
      current.copyWith(sellByLengthOnly: value);

  CatalogFilters withMinRating(CatalogFilters current, double value) =>
      current.copyWith(minRating: value);

  CatalogFilters clearedFabricFilters(CatalogFilters current) =>
      current.copyWith(clearFabricFilters: true);

  CatalogFilters withRemnantsOnly(CatalogFilters current, bool value) =>
      current.copyWith(remnantsOnly: value);

  /// Raw query is preserved exactly; trimming stays in the cubit, which
  /// also owns recents and the debounce.
  CatalogFilters withQuery(CatalogFilters current, String query) =>
      current.copyWith(query: query);

  CatalogFilters cleared() => const CatalogFilters();
}
