import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../domain/entities/product_review.dart';
import '../cubit/product_reviews_loader_cubit.dart';
import '../widgets/reviews/review_tile.dart';

/// Read-only standalone reviews route (Checkpoint B, screen 13).
///
/// The inline details list keeps its own 10-tile cap; this route shows the
/// full review history for the product. It deliberately has no write or
/// submit affordance — moderation stays in the existing details sheet and
/// the admin queue.
final class ReviewsPage extends StatelessWidget {
  const ReviewsPage({
    super.key,
    required this.reviews,
    this.productName,
  });

  final List<ProductReview> reviews;
  final String? productName;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final name = productName;
    final count = reviews.length;
    final total = reviews.fold<int>(0, (sum, r) => sum + r.rating);
    final average = count == 0 ? 0.0 : total / count;
    final filledStars = average.round();

    // Index 0 is five stars, index 4 is one star.
    final distribution = List<int>.filled(5, 0);
    for (final review in reviews) {
      final index = 5 - review.rating;
      if (index >= 0 && index < 5) distribution[index]++;
    }
    final maxCount = distribution.fold<int>(0, (a, b) => a > b ? a : b);

    return ResponsiveScaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.customerReviews),
            if (name != null && name.isNotEmpty)
              Text(
                name,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () {
            if (context.canPop()) context.pop();
          },
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsetsDirectional.all(16),
        // 0 = rating summary, 1 = gap, 2.. = one tile per review.
        itemCount: reviews.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return AppCard(
              child: Padding(
                padding: const EdgeInsetsDirectional.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          average.toStringAsFixed(1),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                            5,
                            (i) => Icon(
                              i < filledStars ? Icons.star : Icons.star_border,
                              size: 16,
                              color: scheme.secondary,
                            ),
                          ),
                        ),
                        Text(
                          '$count',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < 5; i++)
                            _RatingBar(
                              stars: 5 - i,
                              count: distribution[i],
                              fraction: maxCount == 0
                                  ? 0
                                  : distribution[i] / maxCount,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (index == 1) return const SizedBox(height: 16);
          final review = reviews[index - 2];
          return Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 12),
            child: ReviewTile(review: review),
          );
        },
      ),
    );
  }
}

final class _RatingBar extends StatelessWidget {
  const _RatingBar({
    required this.stars,
    required this.count,
    required this.fraction,
  });

  final int stars;
  final int count;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: Text('$stars'),
          ),
          Icon(Icons.star, size: 12, color: scheme.secondary),
          const SizedBox(width: 8),
          Expanded(
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
            ),
          ),
          const SizedBox(width: 8),
          // P2-15: a minimum width, not a fixed one, so large counts
          // and scaled-up text grow the cell instead of clipping.
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(
              '$count',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Route entry for `/reviews/:productId` (P2-24): renders the state of
/// the [ProductReviewsLoaderCubit] the composition root provides. The
/// cubit fetches the full approved history by product id instead of the
/// list crossing the route boundary through `extra`; a failed fetch
/// shows the shared error state with a retry, and success renders the
/// unchanged [ReviewsPage].
final class ReviewsLoaderPage extends StatelessWidget {
  const ReviewsLoaderPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocBuilder<ProductReviewsLoaderCubit, ProductReviewsLoaderState>(
      builder: (context, state) => switch (state) {
        ProductReviewsReady(:final reviews) => ReviewsPage(reviews: reviews),
        ProductReviewsLoading() => Scaffold(
            appBar: AppBar(title: Text(l.customerReviews)),
            body: const FeedbackView(type: FeedbackViewType.loading),
          ),
        ProductReviewsError() => Scaffold(
            appBar: AppBar(title: Text(l.customerReviews)),
            body: FeedbackView(
              type: FeedbackViewType.error,
              onAction: () =>
                  context.read<ProductReviewsLoaderCubit>().reload(),
            ),
          ),
      },
    );
  }
}
