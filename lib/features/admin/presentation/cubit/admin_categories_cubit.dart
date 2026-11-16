import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_repository.dart';

enum AdminCategoriesStatus { initial, loading, ready, error }

/// State for the read-only admin categories hub destination.
final class AdminCategoriesState extends Equatable {
  const AdminCategoriesState({
    this.status = AdminCategoriesStatus.initial,
    this.categories = const [],
    this.errorMessage,
    this.errorCode,
  });

  final AdminCategoriesStatus status;
  final List<AdminCategory> categories;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  AdminCategoriesState copyWith({
    AdminCategoriesStatus? status,
    List<AdminCategory>? categories,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminCategoriesState(
        status: status ?? this.status,
        categories: categories ?? this.categories,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [status, categories, errorMessage, errorCode];
}

/// Owns the category list state for the admin hub. Behavior-preserving
/// migration of the page's previous `setState` load: same repository call,
/// same loading / error / empty / data sequence.
class AdminCategoriesCubit extends Cubit<AdminCategoriesState> {
  AdminCategoriesCubit({required AdminRepository repository})
      : _repository = repository,
        super(const AdminCategoriesState());

  final AdminRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(
      status: AdminCategoriesStatus.loading,
      errorMessage: null,
      errorCode: null,
    ));
    final result = await _repository.getAllCategories();
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminCategoriesStatus.ready,
          categories: value,
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminCategoriesStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }
}
