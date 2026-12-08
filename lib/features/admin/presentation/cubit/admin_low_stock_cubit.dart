import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/low_stock_variant.dart';
import '../../domain/repositories/admin_catalog_port.dart';
import '../../domain/repositories/admin_sales_port.dart';
import 'admin_status.dart';

/// State of the low-stock feed.
final class AdminLowStockState extends Equatable {
  const AdminLowStockState({
    this.status = AdminStatus.initial,
    this.products = const [],
    this.errorMessage,
    this.errorCode,
  });

  final AdminStatus status;
  final List<LowStockVariant> products;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  AdminLowStockState copyWith({
    AdminStatus? status,
    List<LowStockVariant>? products,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminLowStockState(
        status: status ?? this.status,
        products: products ?? this.products,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [status, products, errorMessage, errorCode];
}

/// Owner of the low-stock feed and its stock writes (extracted from
/// `AdminCubit`).
///
/// Depends on the narrow sales and catalog ports instead of the admin
/// facade: the sales port serves the alert list, the catalog port performs
/// the stock write that then refreshes it.
final class AdminLowStockCubit extends Cubit<AdminLowStockState> {
  AdminLowStockCubit({
    required AdminSalesPort sales,
    required AdminCatalogPort catalog,
  })  : _sales = sales,
        _catalog = catalog,
        super(const AdminLowStockState());

  final AdminSalesPort _sales;
  final AdminCatalogPort _catalog;

  /// Loads variants below [threshold].
  Future<void> loadLowStockProducts({int threshold = 5}) async {
    final result = await _sales.getLowStockProducts(threshold: threshold);
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(status: AdminStatus.ready, products: value));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Writes a new stock level, then reloads the feed on success.
  Future<void> updateStock(String variantId, int newStock) async {
    final result = await _catalog.updateStock(variantId, newStock);
    if (isClosed) return;
    switch (result) {
      case Success():
        await loadLowStockProducts();
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Clears a surfaced error without dropping the loaded rows.
  void clearError() {
    if (state.status == AdminStatus.error) {
      emit(state.copyWith(status: AdminStatus.ready));
    }
  }
}
