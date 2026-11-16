import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_repository.dart';

enum AdminProductsStatus { initial, loading, ready, error }

/// State for the admin product manage list.
final class AdminProductsState extends Equatable {
  const AdminProductsState({
    this.status = AdminProductsStatus.initial,
    this.products = const [],
    this.errorMessage,
    this.errorCode,
  });

  final AdminProductsStatus status;
  final List<AdminProduct> products;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  AdminProductsState copyWith({
    AdminProductsStatus? status,
    List<AdminProduct>? products,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminProductsState(
        status: status ?? this.status,
        products: products ?? this.products,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [status, products, errorMessage, errorCode];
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
}
