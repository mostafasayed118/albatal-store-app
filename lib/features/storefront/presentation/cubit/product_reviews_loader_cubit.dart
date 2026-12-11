import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/product_review.dart';
import '../../domain/repositories/reviews_repository.dart';

/// States for the `/reviews/:productId` loader (P2-24): the route carries
/// only the product id, so the cubit fetches the approved history. Data
/// access lives here, not in the page, per the presentation/data
/// layering guard.
sealed class ProductReviewsLoaderState {
  const ProductReviewsLoaderState();
}

/// Fetch in flight (also the initial state).
final class ProductReviewsLoading extends ProductReviewsLoaderState {
  const ProductReviewsLoading();
}

/// The approved history for the product.
final class ProductReviewsReady extends ProductReviewsLoaderState {
  const ProductReviewsReady(this.reviews);

  final List<ProductReview> reviews;
}

/// The fetch failed or threw.
final class ProductReviewsError extends ProductReviewsLoaderState {
  const ProductReviewsError();
}

/// Loads the review history for one product for the reviews route entry.
final class ProductReviewsLoaderCubit extends Cubit<ProductReviewsLoaderState> {
  ProductReviewsLoaderCubit(this._repository)
      : super(const ProductReviewsLoading());

  final ReviewsRepository _repository;
  String? _productId;

  /// Fetches the approved reviews for [productId].
  Future<void> load(String productId) async {
    _productId = productId;
    emit(const ProductReviewsLoading());
    try {
      final result = await _repository.fetchForProduct(productId);
      if (isClosed) return;
      if (result is Success<List<ProductReview>>) {
        emit(ProductReviewsReady(result.value));
      } else {
        emit(const ProductReviewsError());
      }
    } catch (_) {
      if (!isClosed) emit(const ProductReviewsError());
    }
  }

  /// Refetches the last requested product (retry affordance).
  Future<void> reload() {
    final productId = _productId;
    return productId == null ? Future.value() : load(productId);
  }
}
