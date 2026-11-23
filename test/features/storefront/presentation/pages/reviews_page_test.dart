import 'package:al_batal_elite/features/storefront/domain/entities/product_review.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/reviews_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/reviews/review_tile.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('a rating of four renders exactly four filled stars',
      (tester) async {
    final review = ProductReview(
      id: 'r1',
      productId: 'p1',
      authorName: 'Fixture Reviewer',
      rating: 4,
      text: 'Four star fabric',
      createdAt: DateTime.utc(2026, 11, 22),
    );

    await tester.pumpWidget(_app(ReviewTile(review: review)));
    await tester.pump();

    expect(find.byIcon(Icons.star), findsNWidgets(4));
    expect(find.byIcon(Icons.star_border), findsOneWidget);
  });

  testWidgets('the standalone reviews route is read-only', (tester) async {
    final review = ProductReview(
      id: 'r1',
      productId: 'p1',
      authorName: 'Fixture Reviewer',
      rating: 4,
      text: 'Four star fabric',
      createdAt: DateTime.utc(2026, 11, 22),
    );

    await tester.pumpWidget(_app(ReviewsPage(reviews: [review])));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewsPage), findsOneWidget);
    expect(find.byType(ReviewTile), findsOneWidget);
    expect(find.text('Write a review'), findsNothing);
  });
}
