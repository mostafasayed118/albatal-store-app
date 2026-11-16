import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_variant.dart';
import '../../domain/repositories/admin_repository.dart';

enum AdminVariantsStatus { initial, loading, ready, error }

/// State for the per-product variant editor.
final class AdminVariantsState extends Equatable {
  const AdminVariantsState({
    this.status = AdminVariantsStatus.initial,
    this.variants = const [],
    this.errorMessage,
    this.errorCode,
  });

  final AdminVariantsStatus status;
  final List<AdminVariant> variants;
  final String? errorMessage;
  final String? errorCode;

  AdminVariantsState copyWith({
    AdminVariantsStatus? status,
    List<AdminVariant>? variants,
    String? errorMessage,
    String? errorCode,
  }) =>
      AdminVariantsState(
        status: status ?? this.status,
        variants: variants ?? this.variants,
        errorMessage: errorMessage,
        errorCode: errorCode,
      );

  @override
  List<Object?> get props => [status, variants, errorMessage, errorCode];
}

/// Owns variant list state and the upsert call for one product. Validation,
/// the dialog's own saving spinner and all localized feedback remain in the
/// page; this cubit is the only place that touches [AdminRepository].
class AdminVariantsCubit extends Cubit<AdminVariantsState> {
  AdminVariantsCubit({
    required this.productId,
    required AdminRepository repository,
  })  : _repository = repository,
        super(const AdminVariantsState());

  final String productId;
  final AdminRepository _repository;
  bool _saving = false;

  Future<void> load() async {
    emit(state.copyWith(
      status: AdminVariantsStatus.loading,
      errorMessage: null,
      errorCode: null,
    ));
    final result = await _repository.getVariants(productId);
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminVariantsStatus.ready,
          variants: value,
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminVariantsStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Upserts one variant and refreshes the list on success. Returns the raw
  /// `Result` so the dialog can preserve its exact pop/error behavior.
  Future<Result<String>> saveVariant({
    required String size,
    required String color,
    required int stock,
    Money? priceOverride,
  }) async {
    if (_saving) {
      return const Failure(AppError('save in flight', code: 'save_in_flight'));
    }
    _saving = true;
    try {
      final result = await _repository.adminUpsertVariant(
        productId: productId,
        size: size,
        color: color,
        stock: stock,
        priceOverride: priceOverride,
      );
      if (isClosed) return result;
      if (result case Success()) await load();
      return result;
    } finally {
      _saving = false;
    }
  }
}
