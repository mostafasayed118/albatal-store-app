import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_repository.dart';

enum AdminProductsStatus { initial, loading, ready, error }

/// View filters over the product list the repository already returned.
enum AdminProductStatusFilter {
  all,
  published,
  draft;

  bool matches(AdminProduct product) => switch (this) {
        AdminProductStatusFilter.all => true,
        AdminProductStatusFilter.published => product.isActive,
        AdminProductStatusFilter.draft => !product.isActive,
      };
}

/// Sort order for the product list. [asLoaded] keeps the server order.
enum AdminProductSort { asLoaded, nameAZ, priceHighToLow, priceLowToHigh }

/// State for the admin product manage list.
final class AdminProductsState extends Equatable {
  const AdminProductsState({
    this.status = AdminProductsStatus.initial,
    this.products = const [],
    this.statusFilter = AdminProductStatusFilter.all,
    this.sort = AdminProductSort.asLoaded,
    this.search = '',
    this.errorMessage,
    this.errorCode,
  });

  final AdminProductsStatus status;
  final List<AdminProduct> products;
  final AdminProductStatusFilter statusFilter;
  final AdminProductSort sort;
  final String search;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  /// Products after search, publish state and sort — the list the page
  /// renders. Never fetches: everything here is already in [products].
  List<AdminProduct> get visibleProducts {
    final query = search.trim().toLowerCase();
    final result = products.where((p) {
      if (!statusFilter.matches(p)) return false;
      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          p.slug.toLowerCase().contains(query);
    }).toList();
    switch (sort) {
      case AdminProductSort.asLoaded:
        break;
      case AdminProductSort.nameAZ:
        result.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case AdminProductSort.priceHighToLow:
        result.sort(
            (a, b) => b.basePrice.minorUnits.compareTo(a.basePrice.minorUnits));
      case AdminProductSort.priceLowToHigh:
        result.sort(
            (a, b) => a.basePrice.minorUnits.compareTo(b.basePrice.minorUnits));
    }
    return result;
  }

  AdminProductsState copyWith({
    AdminProductsStatus? status,
    List<AdminProduct>? products,
    AdminProductStatusFilter? statusFilter,
    AdminProductSort? sort,
    String? search,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminProductsState(
        status: status ?? this.status,
        products: products ?? this.products,
        statusFilter: statusFilter ?? this.statusFilter,
        sort: sort ?? this.sort,
        search: search ?? this.search,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props =>
      [status, products, statusFilter, sort, search, errorMessage, errorCode];
}

/// Owns the product list for the admin hub. Behavior-preserving migration
/// of the page's previous `setState` load: the route still decides when a
/// returned "changed" signal means the list must be refreshed.
class AdminProductsCubit extends Cubit<AdminProductsState> {
  AdminProductsCubit({required AdminRepository repository})
      : _repository = repository,
        super(const AdminProductsState());

  final AdminRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(
      status: AdminProductsStatus.loading,
      errorMessage: null,
      errorCode: null,
    ));
    final result = await _repository.getAllProducts();
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminProductsStatus.ready,
          products: value,
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminProductsStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// View-only filters: they never hit the repository, so a reload keeps
  /// the admin's current search/sort (matching the order queue contract).
  void setStatusFilter(AdminProductStatusFilter filter) {
    if (state.statusFilter == filter) return;
    emit(state.copyWith(statusFilter: filter));
  }

  void setSort(AdminProductSort sort) {
    if (state.sort == sort) return;
    emit(state.copyWith(sort: sort));
  }

  void setSearch(String value) {
    if (state.search == value) return;
    emit(state.copyWith(search: value));
  }
}
