import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_repository.dart';
import '../widgets/product_edit_loaders.dart';

/// UI state for the product create/edit form. Controllers and the Form key
/// stay on the page; everything that comes from the repository lives here.
final class AdminProductEditState extends Equatable {
  const AdminProductEditState({
    this.categories = const [],
    this.selectedCategoryId,
    this.loadingCategories = true,
    this.loadingProduct = false,
    this.submitting = false,
  });

  final List<AdminCategory> categories;
  final String? selectedCategoryId;
  final bool loadingCategories;
  final bool loadingProduct;
  final bool submitting;

  AdminProductEditState copyWith({
    List<AdminCategory>? categories,
    String? selectedCategoryId,
    bool clearSelectedCategoryId = false,
    bool? loadingCategories,
    bool? loadingProduct,
    bool? submitting,
  }) =>
      AdminProductEditState(
        categories: categories ?? this.categories,
        selectedCategoryId: clearSelectedCategoryId
            ? null
            : (selectedCategoryId ?? this.selectedCategoryId),
        loadingCategories: loadingCategories ?? this.loadingCategories,
        loadingProduct: loadingProduct ?? this.loadingProduct,
        submitting: submitting ?? this.submitting,
      );

  @override
  List<Object?> get props => [
        categories,
        selectedCategoryId,
        loadingCategories,
        loadingProduct,
        submitting,
      ];
}

/// Owns the product form's repository reads and the upsert write. The
/// previous page's degraded category fallback, single-row prefill fetch and
/// double-submit guard are reproduced exactly; validation and localized
/// feedback remain in the view.
class AdminProductEditCubit extends Cubit<AdminProductEditState> {
  AdminProductEditCubit({
    required this.repository,
    String? selectedCategoryId,
  }) : super(AdminProductEditState(selectedCategoryId: selectedCategoryId));

  final AdminRepository repository;

  Future<void> loadCategories() async {
    final loaded = await loadProductEditCategories(
      repository: repository,
      selectedCategoryId: state.selectedCategoryId,
    );
    if (isClosed) return;
    emit(state.copyWith(
      categories: loaded.categories,
      selectedCategoryId: loaded.selectedId,
      loadingCategories: false,
    ));
  }

  /// Fetches the product row for prefill. Returns the same failure details
  /// the page previously surfaced with a floating message.
  Future<
      ({
        AdminProduct? product,
        String? failureCode,
        String? failureMessage,
      })> loadProduct(String productId) async {
    emit(state.copyWith(loadingProduct: true));
    final loaded = await fetchProductForEdit(
      repository: repository,
      productId: productId,
    );
    if (!isClosed) emit(state.copyWith(loadingProduct: false));
    return loaded;
  }

  void selectCategory(String? id) =>
      emit(state.copyWith(selectedCategoryId: id));

  Future<Result<String>> saveProduct({
    required String? id,
    required String name,
    required String slug,
    String? description,
    String? composition,
    String? care,
    String? origin,
    int? widthCm,
    int? gsm,
    required bool sellByLength,
    double? minCutMeters,
    required String categoryId,
    required Money basePrice,
    required bool isActive,
  }) async {
    if (state.submitting || state.loadingProduct) {
      return const Failure(
        AppError('save in flight', code: 'product_save_in_flight'),
      );
    }
    emit(state.copyWith(submitting: true));
    try {
      return await repository.adminUpsertProduct(
        id: id,
        name: name,
        slug: slug,
        description: description,
        composition: composition,
        care: care,
        origin: origin,
        widthCm: widthCm,
        gsm: gsm,
        sellByLength: sellByLength,
        minCutMeters: minCutMeters,
        categoryId: categoryId,
        basePrice: basePrice,
        isActive: isActive,
      );
    } finally {
      if (!isClosed) emit(state.copyWith(submitting: false));
    }
  }
}
