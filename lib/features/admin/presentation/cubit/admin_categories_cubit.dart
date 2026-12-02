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
    this.saveError,
    this.saveErrorCode,
  });

  final AdminCategoriesStatus status;
  final List<AdminCategory> categories;
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  /// Failure from a create/update write, kept off [errorMessage] so a
  /// bounced save never blanks the already-loaded directory.
  final String? saveError;
  final String? saveErrorCode;

  AdminCategoriesState copyWith({
    AdminCategoriesStatus? status,
    List<AdminCategory>? categories,
    String? errorMessage,
    String? errorCode,
    String? saveError,
    String? saveErrorCode,
    bool clearSaveError = false,
  }) =>
      AdminCategoriesState(
        status: status ?? this.status,
        categories: categories ?? this.categories,
        errorMessage: errorMessage,
        errorCode: errorCode,
        saveError: clearSaveError ? null : (saveError ?? this.saveError),
        saveErrorCode:
            clearSaveError ? null : (saveErrorCode ?? this.saveErrorCode),
      );

  @override
  List<Object?> get props => [
        status,
        categories,
        errorMessage,
        errorCode,
        saveError,
        saveErrorCode,
      ];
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

  /// Creates a category and reloads on success. Returns whether the write
  /// landed so the page can choose between a confirmation and an error.
  Future<bool> createCategory({
    required String name,
    String? slug,
    int sortOrder = 0,
  }) async {
    final result = await _repository.adminCreateCategory(
      name: name,
      slug: slug,
      sortOrder: sortOrder,
    );
    if (isClosed) return false;
    switch (result) {
      case Success():
        await load();
        return !isClosed;
      case Failure(:final error):
        emit(state.copyWith(
          saveError: error.message,
          saveErrorCode: error.code,
        ));
        return false;
    }
  }

  /// Updates a category and reloads on success. Same ack contract as
  /// [createCategory].
  Future<bool> updateCategory({
    required String id,
    required String name,
    required String slug,
    required bool isActive,
    required int sortOrder,
  }) async {
    final result = await _repository.adminUpdateCategory(
      id: id,
      name: name,
      slug: slug,
      isActive: isActive,
      sortOrder: sortOrder,
    );
    if (isClosed) return false;
    switch (result) {
      case Success():
        await load();
        return !isClosed;
      case Failure(:final error):
        emit(state.copyWith(
          saveError: error.message,
          saveErrorCode: error.code,
        ));
        return false;
    }
  }

  void clearSaveError() {
    if (state.saveError == null && state.saveErrorCode == null) return;
    emit(state.copyWith(clearSaveError: true));
  }
}
